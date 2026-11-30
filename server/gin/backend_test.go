package main

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"testing"
	"time"
)

func TestSubscriptionFlow(t *testing.T) {
	cfg := Config{Mode: "mock", Listen: "127.0.0.1:8080", Upstream: "http://127.0.0.1:8081", AppID: "test", Database: filepath.Join(t.TempDir(), "mock.db"), MockSecret: "test-secret", Users: map[string]int64{"a": 1, "b": 2}, Combos: map[string]int{"month": 1}}
	makeApp := func(c Config) *App {
		a, e := openApp(c)
		if e != nil {
			t.Fatal(e)
		}
		t.Cleanup(func() { a.db.Close() })
		return a
	}
	provider := makeApp(cfg)
	up := httptest.NewServer(mockRoutes(provider))
	defer up.Close()
	cfg.Upstream = up.URL
	cfg.Database = filepath.Join(t.TempDir(), "business.db")
	a := makeApp(cfg)
	h := a.routes()
	call := func(handler http.Handler, method, path, user string, body any, sign bool, want int) json.RawMessage {
		t.Helper()
		raw, _ := json.Marshal(body)
		r := httptest.NewRequest(method, path, bytes.NewReader(raw))
		if sign {
			a.signer.Sign(r, raw)
		}
		r.Header.Set("Authorization", "Bearer "+user)
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("%s: got %d %s", path, w.Code, w.Body.String())
		}
		var v struct{ Data json.RawMessage }
		if e := json.Unmarshal(w.Body.Bytes(), &v); e != nil {
			t.Fatal(e)
		}
		return v.Data
	}
	plans := call(h, "GET", "/plans", "a", nil, false, 200)
	var ps []Product
	json.Unmarshal(plans, &ps)
	if len(ps) != 1 || ps[0].ProductNo != "month" {
		t.Fatal(string(plans))
	}
	membershipFor := func(user, query string, active bool, end int64) {
		t.Helper()
		raw := call(h, "GET", "/me/membership"+query, user, nil, false, 200)
		var m membership
		json.Unmarshal(raw, &m)
		if m.Active != active || m.End != end {
			t.Fatalf("membership %s", raw)
		}
	}
	now := time.Now().UnixMilli()
	v := Event{UserID: 1, Bill: "first", Product: "month", ProductID: "local.month", Combo: 1, Start: now - 2000, End: now + 60000, Status: 2, Platform: 2, PayType: 6, OrderType: 3}
	send := func(v Event) { call(h, "POST", "/callbacks/subscription", "", v, true, 200) }
	call(h, "POST", "/callbacks/subscription", "", v, false, 401)
	send(v)
	membershipFor("a", "", false, 0)
	p := map[string]string{"productNo": "month", "payToken": "test-token"}
	call(h, "POST", "/purchase", "a", p, false, 200)
	membershipFor("a", "", true, v.End)
	send(v)
	membershipFor("a", "", true, v.End)
	call(h, "POST", "/restore", "a", p, false, 200)
	call(h, "POST", "/restore", "b", p, false, 409)
	membershipFor("b", "", false, 0)
	old := v
	v.Start = now - 1000
	v.End += 60000
	v.Bill = "renew"
	send(v)
	membershipFor("a", "", true, v.End)
	old.Status = 5
	send(old)
	membershipFor("a", "", true, v.End)
	v.Status = 5
	send(v)
	v.Status = 2
	send(v)
	membershipFor("a", "", false, 0)
	v.Start = now
	v.End += 60000
	v.Bill = "missed"
	call(mockRoutes(provider), "POST", "/local/subscriptions/"+mockID("test-token")+"/event", "", v, true, 200)
	membershipFor("a", "?refresh=1", true, v.End)
	up.Close()
	membershipFor("a", "?refresh=1", true, v.End)
}

func TestBusinessAccounts(t *testing.T) {
	var confirmed bool
	issuer := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		tkn := r.Header.Get("Authorization")
		if tkn != "Bearer token-a" && tkn != "Bearer token-b" {
			http.Error(w, "expired", 401)
			return
		}
		if r.Method == "DELETE" {
			confirmed = true
			w.WriteHeader(204)
			return
		}
		uid := 1
		if tkn == "Bearer token-b" {
			uid = 2
		}
		json.NewEncoder(w).Encode(map[string]any{"active": true, "userId": uid})
	}))
	defer issuer.Close()
	cfg := Config{Mode: "business", Listen: "127.0.0.1:8180", Database: filepath.Join(t.TempDir(), "accounts.db"), IdentityURL: issuer.URL, DeleteURL: issuer.URL}
	a, err := openApp(cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer a.db.Close()
	a.client = issuer.Client()
	router := a.routes()
	call := func(method, path, token string, want int) json.RawMessage {
		t.Helper()
		r := httptest.NewRequest(method, path, nil)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		router.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("%s %s: %d %s", method, path, w.Code, w.Body.String())
		}
		var v struct{ Data json.RawMessage }
		json.Unmarshal(w.Body.Bytes(), &v)
		return v.Data
	}
	call("GET", "/me", "invalid", 401)
	call("PUT", "/me/favorites/stand", "token-a", 200)
	call("PUT", "/me/favorites/stand", "token-a", 200)
	if string(call("GET", "/me/favorites", "token-a", 200)) != `["stand"]` {
		t.Fatal("duplicate or missing favorite")
	}
	if string(call("GET", "/me/favorites", "token-b", 200)) != "[]" {
		t.Fatal("cross-account leak")
	}
	call("PUT", "/me/favorites/stand", "token-b", 200)
	call("DELETE", "/me/favorites/stand", "token-a", 200)
	call("DELETE", "/me/account", "token-a", 200)
	if !confirmed {
		t.Fatal("external deletion not confirmed")
	}
	call("GET", "/me", "token-a", 401)
	if string(call("GET", "/me/favorites", "token-b", 200)) != `["stand"]` {
		t.Fatal("other user's data changed")
	}
}
