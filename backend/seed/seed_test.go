//go:build dev

package seed

import (
	"testing"

	_ "github.com/aspersieman/daisy/backend/migrations"
	"github.com/pocketbase/pocketbase/core"
)

func testApp(t *testing.T) core.App {
	t.Helper()
	app := core.NewBaseApp(core.BaseAppConfig{DataDir: t.TempDir()})
	if err := app.Bootstrap(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = app.ResetBootstrapState() })
	if err := app.RunAllMigrations(); err != nil {
		t.Fatal(err)
	}
	return app
}

func createUser(t *testing.T, app core.App, email string) *core.Record {
	t.Helper()
	users, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatal(err)
	}
	user := core.NewRecord(users)
	user.SetEmail(email)
	user.SetPassword(Password)
	if err := app.Save(user); err != nil {
		t.Fatal(err)
	}
	return user
}

func TestSeedAndReset(t *testing.T) {
	app := testApp(t)
	other := createUser(t, app, "other@example.com")
	created, err := Run(app, false)
	if err != nil || !created {
		t.Fatalf("first seed: created=%v err=%v", created, err)
	}
	user, err := app.FindAuthRecordByEmail("users", Email)
	if err != nil || user.Id != userID || !user.ValidatePassword(Password) {
		t.Fatalf("demo account: user=%v err=%v", user, err)
	}
	entries, err := app.FindRecordsByFilter("entries", "owner = {:owner}", "", 0, 0, map[string]any{"owner": user.Id})
	if err != nil || len(entries) < 30 {
		t.Fatalf("demo entries: count=%d err=%v", len(entries), err)
	}
	firstID := entries[0].Id
	created, err = Run(app, false)
	if err != nil || created {
		t.Fatalf("repeat seed: created=%v err=%v", created, err)
	}
	if _, err := app.FindRecordById("entries", firstID); err != nil {
		t.Fatalf("repeat seed changed existing entries: %v", err)
	}
	created, err = Run(app, true)
	if err != nil || !created {
		t.Fatalf("reset: created=%v err=%v", created, err)
	}
	if _, err := app.FindRecordById("entries", firstID); err == nil {
		t.Fatal("reset did not remove the old demo entries")
	}
	if _, err := app.FindRecordById("users", other.Id); err != nil {
		t.Fatalf("reset removed an unrelated account: %v", err)
	}
}

func TestSeedRefusesExistingEmail(t *testing.T) {
	app := testApp(t)
	other := createUser(t, app, Email)
	for _, reset := range []bool{false, true} {
		if _, err := Run(app, reset); err == nil {
			t.Fatalf("expected a conflict with reset=%v", reset)
		}
		if _, err := app.FindRecordById("users", other.Id); err != nil {
			t.Fatalf("existing user was changed: %v", err)
		}
	}
}
