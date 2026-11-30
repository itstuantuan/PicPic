package main

import (
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"github.com/gin-gonic/gin"
	"io"
	"net/http"
	"net/url"
	"time"
)

type Event struct {
	UserID    int64  `json:"userId"`
	Bill      string `json:"billOrderId"`
	Product   string `json:"productNo"`
	ProductID string `json:"productId"`
	Start     int64  `json:"startAt"`
	End       int64  `json:"endAt"`
	Trial     bool   `json:"trial"`
	Combo     int    `json:"comboId"`
	Status    int    `json:"status"`
	Platform  int    `json:"platform"`
	PayType   int    `json:"payType"`
	OrderType int    `json:"orderType"`
}

func (a *App) callback(c *gin.Context) {
	b, e := io.ReadAll(http.MaxBytesReader(c.Writer, c.Request.Body, 1<<20))
	if e != nil {
		ginError(c, 400, "请求过大")
		return
	}
	if !a.signer.Verify(c.Request, b) {
		ginError(c, 401, "签名无效")
		return
	}
	var v Event
	if json.Unmarshal(b, &v) != nil || v.UserID <= 0 || v.Bill == "" || v.Product == "" || v.ProductID == "" || v.Platform != 2 || v.PayType != 6 || v.OrderType != 3 || v.Combo <= 0 || a.cfg.Combos[v.Product] != v.Combo || v.Status < 0 || v.Status > 7 || v.Start <= 0 || v.End < v.Start {
		ginError(c, 422, "回调字段无效")
		return
	}
	canonical, _ := json.Marshal(v)
	sum := sha256.Sum256(canonical)
	tx, e := a.db.Begin()
	if e != nil {
		ginReply(c, 500, 1034, nil)
		return
	}
	defer tx.Rollback()
	if gone, err := deleted(tx, v.UserID); err != nil {
		ginReply(c, 500, 1034, nil)
		return
	} else if gone {
		ginReply(c, 200, 0, nil)
		return
	}
	_, e = tx.Exec("INSERT OR IGNORE INTO events(digest,bill,uid,product,status,starts,ends,trial) VALUES(?,?,?,?,?,?,?,?)", hex.EncodeToString(sum[:]), v.Bill, v.UserID, v.Product, v.Status, v.Start, v.End, v.Trial)
	if e == nil {
		e = a.attach(tx, v.UserID, v.Product)
	}
	if e != nil || tx.Commit() != nil {
		ginReply(c, 500, 1034, nil)
		return
	}
	ginReply(c, 200, 0, nil)
}

// The upstream callback has no subscription ID. Keep unmatched events durable.
// The ownership key is usable only while there is one local candidate.
func (a *App) attach(tx *sql.Tx, uid int64, product string) error {
	_, e := tx.Exec(`UPDATE events SET sub=(SELECT CASE WHEN COUNT(*)=1 THEN MIN(id) END FROM subscriptions WHERE uid=? AND product=?)
 WHERE uid=? AND product=?`, uid, product, uid, product)
	return e
}

type snapshot struct {
	SubscriptionID, ProductNo, AppID                                 string
	UserID, PeriodStart, PeriodEnd, TrialStart, TrialEnd, UpdateTime int64
	Status, PayType, Platform                                        int
}

func (a *App) refresh(r *http.Request, id, product string, uid int64) bool {
	var s snapshot
	e := a.post(r.Context(), fmt.Sprintf("/api/order/v1/subscriptions/%s/%d", url.PathEscape(id), uid), map[string]any{"userId": uid, "subscriptionId": id}, &s)
	if e != nil || s.SubscriptionID != id || s.UserID != uid || s.ProductNo != product || s.AppID != a.cfg.AppID || s.PayType != 6 || s.Platform != 2 || s.UpdateTime <= 0 || s.Status < 0 || s.Status > 7 {
		return false
	}
	start, end := s.PeriodStart, s.PeriodEnd
	if s.Status == 1 {
		start, end = s.TrialStart, s.TrialEnd
	}
	_, e = a.db.Exec("UPDATE subscriptions SET state=?,starts=?,ends=?,trial=?,revision=? WHERE id=? AND revision<?", s.Status, start, end, s.Status == 1, s.UpdateTime, id, s.UpdateTime)
	return e == nil
}

type membership struct {
	Active  bool   `json:"active"`
	Product string `json:"productNo,omitempty"`
	Trial   bool   `json:"trial"`
	End     int64  `json:"endAt,omitempty"`
	Sync    string `json:"sync"`
}

// Fold periods at read time. A refund dominates grants for the same bill,
// and later periods are independent of refunds for older bills.
func (a *App) member(c *gin.Context) {
	uid := c.GetInt64("userID")
	rows, e := a.db.Query("SELECT id,product FROM subscriptions WHERE uid=?", uid)
	if e != nil {
		ginError(c, 500, "数据库错误")
		return
	}
	ids := map[string]string{}
	for rows.Next() {
		var id, p string
		if rows.Scan(&id, &p) != nil {
			rows.Close()
			ginError(c, 500, "读取失败")
			return
		}
		ids[id] = p
	}
	e = rows.Err()
	rows.Close()
	if e != nil {
		ginError(c, 500, "读取失败")
		return
	}
	m := membership{Sync: "local"}
	if c.Query("refresh") == "1" {
		m.Sync = "verified"
		for id, p := range ids {
			if !a.refresh(c.Request, id, p, uid) {
				m.Sync = "cached"
			}
		}
	}
	now := time.Now().UnixMilli()
	e = a.db.QueryRow(`WITH periods AS (
 SELECT id AS sub,product,state AS status,starts,ends,trial FROM subscriptions WHERE uid=?
 UNION ALL
 SELECT e.sub,e.product,e.status,e.starts,e.ends,e.trial FROM events e JOIN subscriptions s ON s.id=e.sub
 WHERE e.uid=? AND NOT EXISTS(SELECT 1 FROM events x WHERE x.sub=e.sub AND x.bill=e.bill AND x.status IN (4,5,6))
 AND (s.revision=0 OR e.starts>s.starts OR (e.starts=s.starts AND s.state IN(1,2,3,7) AND e.ends<=s.ends))
 )
 SELECT p.product,p.ends,p.trial FROM periods p WHERE p.status IN(1,2,3,7) AND p.starts<=? AND p.ends>?
 AND NOT EXISTS(SELECT 1 FROM events x WHERE x.sub=p.sub AND x.starts=p.starts AND x.status IN(4,5,6))
 AND NOT EXISTS(SELECT 1 FROM events newer WHERE newer.sub=p.sub
 AND newer.starts>p.starts AND newer.starts<=? AND newer.status IN(1,2,3,4,5,7))
 ORDER BY p.starts DESC,p.ends DESC,p.product LIMIT 1`, uid, uid, now, now, now).Scan(&m.Product, &m.End, &m.Trial)
	if e != nil && e != sql.ErrNoRows {
		ginError(c, 500, "读取权益失败")
		return
	}
	m.Active = e == nil
	ginReply(c, 200, 0, m)
}
