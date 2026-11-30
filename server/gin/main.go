package main

import (
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"database/sql"
	_ "embed"
	"encoding/hex"
	"encoding/json"
	"errors"
	"github.com/gin-gonic/gin"
	_ "github.com/mattn/go-sqlite3"
	"io"
	"log"
	"net"
	"net/http"
	"net/url"
	"os"
	"strings"
	"time"
)

//go:embed migrations/001.sql
var migration string

type Config struct {
	Mode, Listen, Upstream, AppID, Database, MockSecret, IdentityURL, DeleteURL string
	Users                                                                       map[string]int64
	Combos                                                                      map[string]int
}
type Signer interface {
	Sign(*http.Request, []byte)
	Verify(*http.Request, []byte) bool
}
type mockKey string

func (k mockKey) sum(b []byte) string {
	h := hmac.New(sha256.New, []byte(k))
	h.Write(b)
	return hex.EncodeToString(h.Sum(nil))
}
func (k mockKey) Sign(r *http.Request, b []byte) { r.Header.Set("X-Mock-Signature", k.sum(b)) }
func (k mockKey) Verify(r *http.Request, b []byte) bool {
	return hmac.Equal([]byte(k.sum(b)), []byte(r.Header.Get("X-Mock-Signature")))
}

type App struct {
	cfg    Config
	db     *sql.DB
	signer Signer
	client *http.Client
}

func openApp(c Config) (*App, error) {
	host, _, err := net.SplitHostPort(c.Listen)
	if err != nil || !net.ParseIP(host).IsLoopback() || c.Database == "" {
		return nil, errors.New("configure loopback listen address and database")
	}
	switch c.Mode {
	case "mock":
		u, e := url.Parse(c.Upstream)
		if e != nil || !net.ParseIP(u.Hostname()).IsLoopback() || u.Scheme != "http" || u.User != nil || c.MockSecret == "" || c.AppID == "" || c.DeleteURL != "" {
			return nil, errors.New("invalid mock configuration")
		}
	case "business":
		if c.IdentityURL == "" || len(c.Users) > 0 {
			return nil, errors.New("business mode requires an identity verifier and no fixture users")
		}
	default:
		return nil, errors.New("unknown mode")
	}
	for _, raw := range []string{c.IdentityURL, c.DeleteURL} {
		if raw != "" {
			u, e := url.Parse(raw)
			if e != nil || u.Scheme != "https" || u.Hostname() == "" || u.User != nil {
				return nil, errors.New("account adapters require HTTPS")
			}
		}
	}
	db, e := sql.Open("sqlite3", c.Database+"?_foreign_keys=on&_busy_timeout=5000&_txlock=immediate")
	if e != nil {
		return nil, e
	}
	db.SetMaxOpenConns(1)
	if _, e = db.Exec(migration); e != nil {
		db.Close()
		return nil, e
	}
	return &App{c, db, mockKey(c.MockSecret), &http.Client{Timeout: 4 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}}, nil
}
func reply(w http.ResponseWriter, status, code int, data any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	json.NewEncoder(w).Encode(map[string]any{"code": code, "data": data})
}
func fail(w http.ResponseWriter, status int, msg string) {
	reply(w, status, status, map[string]string{"error": msg})
}
func (a *App) post(ctx context.Context, path string, in, out any) error {
	b, e := json.Marshal(in)
	if e != nil {
		return e
	}
	r, e := http.NewRequestWithContext(ctx, "POST", a.cfg.Upstream+path, bytes.NewReader(b))
	if e != nil {
		return e
	}
	r.Header.Set("Content-Type", "application/json")
	a.signer.Sign(r, b)
	res, e := a.client.Do(r)
	if e != nil {
		return e
	}
	defer res.Body.Close()
	var v struct {
		Code *int
		Data json.RawMessage
	}
	if res.StatusCode != 200 || json.NewDecoder(io.LimitReader(res.Body, 4<<20)).Decode(&v) != nil || v.Code == nil || *v.Code != 0 || len(v.Data) == 0 || string(v.Data) == "null" {
		return errors.New("payment service rejected request")
	}
	return json.Unmarshal(v.Data, out)
}
func (a *App) routes() http.Handler {
	router := gin.New()
	router.Use(gin.Recovery())
	router.RedirectTrailingSlash = false
	router.HandleMethodNotAllowed = true
	users := router.Group("/", a.requireUser)
	users.GET("/me", func(c *gin.Context) { ginReply(c, 200, 0, gin.H{"userId": c.GetInt64("userID")}) })
	users.GET("/me/favorites", a.favorites)
	users.PUT("/me/favorites/:pose", a.changeFavorite)
	users.DELETE("/me/favorites/:pose", a.changeFavorite)
	users.DELETE("/me/account", a.deleteAccount)
	if a.cfg.Mode == "business" {
		return router
	}
	users.GET("/plans", a.plans)
	users.POST("/purchase", a.purchase)
	users.POST("/restore", a.purchase)
	users.GET("/me/membership", a.member)
	router.POST("/callbacks/subscription", a.callback)
	return router
}

func (a *App) requireUser(c *gin.Context) {
	token, ok := strings.CutPrefix(c.GetHeader("Authorization"), "Bearer ")
	if !ok || token == "" {
		c.Abort()
		ginError(c, 401, "需要登录")
		return
	}
	uid, status := a.verifyIdentity(c.Request.Context(), token)
	if status != 200 {
		c.Abort()
		if status == 401 {
			ginError(c, status, "需要登录")
		} else {
			ginError(c, status, "账号验证服务不可用")
		}
		return
	}
	gone, err := deleted(a.db, uid)
	if err != nil || gone {
		c.Abort()
		if err != nil {
			ginError(c, 500, "账号查询失败")
		} else {
			ginError(c, 401, "账号已注销")
		}
		return
	}
	c.Set("userID", uid)
	c.Next()
}

func ginReply(c *gin.Context, status, code int, data any) {
	c.JSON(status, gin.H{"code": code, "data": data})
}
func ginError(c *gin.Context, status int, msg string) {
	ginReply(c, status, status, gin.H{"error": msg})
}

type Product struct {
	ProductNo       string `json:"productNo"`
	ProductID       string `json:"productId"`
	ProductName     string `json:"productName"`
	BillingInterval int    `json:"billingInterval"`
	Amount          int    `json:"amount"`
	Currency        string `json:"currency"`
}

func (a *App) plans(c *gin.Context) {
	var p []Product
	e := a.post(c.Request.Context(), "/api/order/v2/orders/product/list", map[string]any{"appId": a.cfg.AppID, "channel": 6, "type": 2, "status": 1}, &p)
	if e != nil {
		ginError(c, 502, "商品查询失败")
		return
	}
	ginReply(c, 200, 0, p)
}
func (a *App) purchase(c *gin.Context) {
	uid := c.GetInt64("userID")
	var p struct {
		ProductNo string `json:"productNo"`
		PayToken  string `json:"payToken" binding:"required"`
	}
	c.Request.Body = http.MaxBytesReader(c.Writer, c.Request.Body, 1<<20)
	if c.ShouldBindJSON(&p) != nil {
		ginError(c, 400, "缺少购买凭证")
		return
	}
	combo := a.cfg.Combos[p.ProductNo]
	if combo <= 0 {
		ginError(c, 422, "缺少套餐映射")
		return
	}
	body := map[string]any{"userId": uid, "productNo": p.ProductNo, "comboId": combo, "payToken": p.PayToken, "platform": "iOS", "payType": 6, "discountType": "0"}
	if c.FullPath() == "/restore" {
		body["payWay"] = 6
	}
	var result struct {
		SubscriptionID string `json:"subscriptionId"`
	}
	if a.post(c.Request.Context(), "/api/order/v2/subscriptions", body, &result) != nil || result.SubscriptionID == "" {
		ginError(c, 502, "订阅提交失败")
		return
	}
	tx, e := a.db.Begin()
	if e != nil {
		ginError(c, 500, "数据库不可用")
		return
	}
	defer tx.Rollback()
	if gone, err := deleted(tx, uid); err != nil || gone {
		ginError(c, 409, "账号不可用")
		return
	}
	_, e = tx.Exec("INSERT INTO subscriptions(id,uid,product) VALUES(?,?,?) ON CONFLICT(id) DO NOTHING", result.SubscriptionID, uid, p.ProductNo)
	var owner int64
	var product string
	if e == nil {
		e = tx.QueryRow("SELECT uid,product FROM subscriptions WHERE id=?", result.SubscriptionID).Scan(&owner, &product)
	}
	if e != nil {
		ginError(c, 500, "保存失败")
		return
	}
	if owner != uid || product != p.ProductNo {
		ginError(c, 409, "订阅归属需核对")
		return
	}
	if e = a.attach(tx, uid, p.ProductNo); e != nil || tx.Commit() != nil {
		ginError(c, 500, "保存失败")
		return
	}
	ginReply(c, 200, 0, result)
}
func main() {
	file := "config.example.json"
	if len(os.Args) > 1 {
		file = os.Args[1]
	}
	b, e := os.ReadFile(file)
	if e != nil {
		log.Fatal(e)
	}
	var c Config
	if e = json.Unmarshal(b, &c); e != nil {
		log.Fatal(e)
	}
	if len(os.Args) > 2 && os.Args[2] == "mock" {
		if c.Mode != "mock" {
			log.Fatal("simulated payments require mock mode")
		}
		c.Database += ".mock"
	}
	a, e := openApp(c)
	if e != nil {
		log.Fatal(e)
	}
	defer a.db.Close()
	addr := c.Listen
	h := a.routes()
	if len(os.Args) > 2 && os.Args[2] == "mock" {
		u, _ := url.Parse(c.Upstream)
		addr = u.Host
		h = mockRoutes(a)
	}
	log.Print("listening on ", addr)
	log.Fatal((&http.Server{Addr: addr, Handler: h, ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 10 * time.Second, WriteTimeout: 20 * time.Second}).ListenAndServe())
}
