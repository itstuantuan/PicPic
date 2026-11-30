package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"
)

// Local test double. Synthetic token hashes identify fixture subscriptions only.
func mockID(token string) string {
	s := sha256.Sum256([]byte(token))
	return "mock-" + hex.EncodeToString(s[:12])
}
func mockRoutes(a *App) http.Handler {
	m := http.NewServeMux()
	m.HandleFunc("POST /api/order/v2/orders/product/list", func(w http.ResponseWriter, r *http.Request) {
		var q struct {
			AppID                 string
			Channel, Type, Status int
		}
		json.NewDecoder(r.Body).Decode(&q)
		p := []Product{}
		if q.AppID == a.cfg.AppID && q.Channel == 6 && q.Type == 2 && q.Status == 1 {
			for k := range a.cfg.Combos {
				p = append(p, Product{k, "local." + k, "本地测试套餐", 1, 990, "CNY"})
			}
		}
		reply(w, 200, 0, p)
	})
	m.HandleFunc("POST /api/order/v2/subscriptions", func(w http.ResponseWriter, r *http.Request) {
		var p struct {
			UserID                        int64
			ProductNo, PayToken, Platform string
			PayType, ComboID, PayWay      int
		}
		if json.NewDecoder(r.Body).Decode(&p) != nil || p.PayToken == "" || p.Platform != "iOS" || p.PayType != 6 || p.ComboID <= 0 || a.cfg.Combos[p.ProductNo] != p.ComboID || (p.PayWay != 0 && p.PayWay != 6) {
			fail(w, 422, "invalid")
			return
		}
		id := mockID(p.PayToken)
		var e error
		if strings.HasPrefix(p.PayToken, "flutter-demo/") {
			if p.PayWay == 6 {
				var found int
				e = a.db.QueryRow("SELECT 1 FROM subscriptions WHERE id=? AND uid=? AND product=?", id, p.UserID, p.ProductNo).Scan(&found)
			} else {
				now := time.Now()
				_, e = a.db.Exec("INSERT INTO subscriptions(id,uid,product,state,starts,ends,revision) VALUES(?,?,?,2,?,?,?) ON CONFLICT DO NOTHING", id, p.UserID, p.ProductNo, now.UnixMilli(), now.AddDate(0, 1, 0).UnixMilli(), now.UnixMilli())
			}
		} else {
			_, e = a.db.Exec("INSERT INTO subscriptions(id,uid,product) VALUES(?,?,?) ON CONFLICT DO NOTHING", id, p.UserID, p.ProductNo)
		}
		if e != nil {
			fail(w, 500, "storage")
			return
		}
		reply(w, 200, 0, map[string]string{"subscriptionId": id})
	})
	m.HandleFunc("POST /api/order/v1/subscriptions/{id}/{uid}", func(w http.ResponseWriter, r *http.Request) {
		uid, _ := strconv.ParseInt(r.PathValue("uid"), 10, 64)
		id := r.PathValue("id")
		s := snapshot{SubscriptionID: id, AppID: a.cfg.AppID, UserID: uid, PayType: 6, Platform: 2}
		e := a.db.QueryRow("SELECT product,state,starts,ends,revision FROM subscriptions WHERE id=? AND uid=?", id, uid).Scan(&s.ProductNo, &s.Status, &s.PeriodStart, &s.PeriodEnd, &s.UpdateTime)
		if e != nil {
			fail(w, 404, "unknown")
			return
		}
		s.TrialStart, s.TrialEnd = s.PeriodStart, s.PeriodEnd
		reply(w, 200, 0, s)
	})
	// Advance the simulated payment ledger independently of callback delivery.
	m.HandleFunc("POST /local/subscriptions/{id}/event", func(w http.ResponseWriter, r *http.Request) {
		var v Event
		if json.NewDecoder(r.Body).Decode(&v) != nil {
			fail(w, 400, "invalid")
			return
		}
		result, e := a.db.Exec("UPDATE subscriptions SET state=?,starts=?,ends=?,revision=MAX(revision+1,?) WHERE id=? AND uid=? AND product=? AND (starts<? OR (starts=? AND (state<>5 OR ?=5)))", v.Status, v.Start, v.End, time.Now().UnixMilli(), r.PathValue("id"), v.UserID, v.Product, v.Start, v.Start, v.Status)
		if e != nil {
			fail(w, 500, "storage")
			return
		}
		n, _ := result.RowsAffected()
		reply(w, 200, 0, n)
	})
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		b, e := io.ReadAll(http.MaxBytesReader(w, r.Body, 1<<20))
		if e != nil || !a.signer.Verify(r, b) {
			fail(w, 401, "invalid signature")
			return
		}
		r.Body = io.NopCloser(bytes.NewReader(b))
		m.ServeHTTP(w, r)
	})
}
