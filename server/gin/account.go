package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"github.com/gin-gonic/gin"
	"io"
	"net/http"
	"strings"
)

func deleted(q interface{ QueryRow(string, ...any) *sql.Row }, uid int64) (bool, error) {
	var exists bool
	err := q.QueryRow("SELECT EXISTS(SELECT 1 FROM deleted_accounts WHERE uid=?)", uid).Scan(&exists)
	return exists, err
}
func (a *App) favorites(c *gin.Context) {
	uid := c.GetInt64("userID")
	rows, err := a.db.Query("SELECT pose FROM favorites WHERE uid=? ORDER BY pose", uid)
	if err != nil {
		ginError(c, 500, "读取收藏失败")
		return
	}
	defer rows.Close()
	poses := []string{}
	for rows.Next() {
		var id string
		if rows.Scan(&id) != nil {
			ginError(c, 500, "读取收藏失败")
			return
		}
		poses = append(poses, id)
	}
	if rows.Err() != nil {
		ginError(c, 500, "读取收藏失败")
		return
	}
	ginReply(c, 200, 0, poses)
}
func (a *App) changeFavorite(c *gin.Context) {
	uid := c.GetInt64("userID")
	id := c.Param("pose")
	if strings.TrimSpace(id) != id || id == "" || len(id) > 128 {
		ginError(c, 400, "无效姿势编号")
		return
	}
	var err error
	if c.Request.Method == http.MethodPut {
		_, err = a.db.Exec("INSERT OR IGNORE INTO favorites(uid,pose) SELECT ?,? WHERE NOT EXISTS(SELECT 1 FROM deleted_accounts WHERE uid=?)", uid, id, uid)
	} else {
		_, err = a.db.Exec("DELETE FROM favorites WHERE uid=? AND pose=?", uid, id)
	}
	if err != nil {
		ginError(c, 500, "更新收藏失败")
		return
	}
	ginReply(c, 200, 0, nil)
}

func (a *App) deleteAccount(c *gin.Context) {
	if a.cfg.IdentityURL != "" && a.cfg.DeleteURL == "" {
		ginError(c, 503, "账号平台尚未配置注销接口")
		return
	}
	uid := c.GetInt64("userID")
	if a.cfg.DeleteURL != "" {
		// Persist intent before the external call, so an interrupted cleanup is auditable.
		_, err := a.db.Exec("INSERT OR IGNORE INTO deletion_requests(uid) VALUES(?)", uid)
		if err != nil {
			ginError(c, 500, "无法保存注销请求")
			return
		}
		req, err := http.NewRequestWithContext(c.Request.Context(), "DELETE", a.cfg.DeleteURL, nil)
		if err != nil {
			ginError(c, 500, "注销配置错误")
			return
		}
		req.Header.Set("Authorization", c.GetHeader("Authorization"))
		res, err := a.client.Do(req)
		if err != nil {
			ginError(c, 503, "账号平台未确认注销")
			return
		}
		defer res.Body.Close()
		if res.StatusCode != 204 {
			ginError(c, 502, "账号平台未确认注销")
			return
		}
	}
	tx, err := a.db.Begin()
	if err != nil {
		ginError(c, 500, "注销失败")
		return
	}
	defer tx.Rollback()
	for _, q := range []string{"INSERT OR IGNORE INTO deleted_accounts(uid) VALUES(?)", "DELETE FROM favorites WHERE uid=?", "DELETE FROM events WHERE uid=?", "DELETE FROM subscriptions WHERE uid=?", "DELETE FROM deletion_requests WHERE uid=?"} {
		if _, err = tx.Exec(q, uid); err != nil {
			ginError(c, 500, "注销失败")
			return
		}
	}
	if tx.Commit() != nil {
		ginError(c, 500, "注销失败")
		return
	}
	ginReply(c, 200, 0, nil)
}

func (a *App) verifyIdentity(ctx context.Context, token string) (int64, int) {
	if a.cfg.IdentityURL == "" {
		uid := a.cfg.Users[token]
		if uid <= 0 {
			return 0, 401
		}
		return uid, 200
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, a.cfg.IdentityURL, nil)
	if err != nil {
		return 0, 503
	}
	req.Header.Set("Authorization", "Bearer "+token)
	res, err := a.client.Do(req)
	if err != nil {
		return 0, 503
	}
	defer res.Body.Close()
	if res.StatusCode == 401 || res.StatusCode == 403 {
		return 0, 401
	}
	var identity struct {
		Active *bool
		UserID int64
	}
	if res.StatusCode != 200 || json.NewDecoder(io.LimitReader(res.Body, 8192)).Decode(&identity) != nil || identity.Active == nil {
		return 0, 503
	}
	if !*identity.Active || identity.UserID <= 0 {
		return 0, 401
	}
	return identity.UserID, 200
}
