//go:build dev

package seed

import (
	"database/sql"
	"errors"
	"fmt"
	"time"

	"github.com/pocketbase/pocketbase/core"
)

const (
	Email    = "demo@example.com"
	Password = "password1234"
	userID   = "daisyseeduser01"
)

// Run creates a dedicated demo account. Reset removes only that account and its entries.
func Run(app core.App, reset bool) (bool, error) {
	created := false
	err := app.RunInTransaction(func(tx core.App) error {
		user, err := tx.FindRecordById("users", userID)
		if err != nil && !errors.Is(err, sql.ErrNoRows) {
			return fmt.Errorf("finding demo account: %w", err)
		}
		if user != nil {
			if user.Email() != Email {
				return fmt.Errorf("demo account ID is already in use by another user")
			}
			if !reset {
				return nil
			}
			if err := tx.Delete(user); err != nil {
				return fmt.Errorf("removing demo account: %w", err)
			}
		}
		existing, err := tx.FindAuthRecordByEmail("users", Email)
		if err != nil && !errors.Is(err, sql.ErrNoRows) {
			return fmt.Errorf("checking demo email: %w", err)
		}
		if existing != nil {
			return fmt.Errorf("demo email %s is already used by another account; no data was changed", Email)
		}
		users, err := tx.FindCollectionByNameOrId("users")
		if err != nil {
			return err
		}
		user = core.NewRecord(users)
		user.Id = userID
		user.SetEmail(Email)
		user.SetPassword(Password)
		user.SetVerified(true)
		user.Set("name", "Demo User")
		if err := tx.Save(user); err != nil {
			return fmt.Errorf("creating demo account: %w", err)
		}
		entries, err := tx.FindCollectionByNameOrId("entries")
		if err != nil {
			return err
		}
		tags := [][]string{
			{"walking", "vegetables"}, {"running", "coffee"}, {"rest", "reading"},
			{"yoga", "fruit"}, {"cycling", "medication"}, {"walking", "sleep"},
			{"strength training", "tea"},
		}
		today := time.Now()
		for i := 59; i >= 0; i-- {
			if i%9 == 0 && i != 0 {
				continue
			}
			entry := core.NewRecord(entries)
			entry.Set("owner", user.Id)
			entry.Set("day", today.AddDate(0, 0, -i).Format("2006-01-02"))
			entry.Set("rating", 4+(i*3)%7)
			entry.Set("tags", tags[i%len(tags)])
			entry.Set("note", "Sample journal entry for exploring Daisy.")
			if err := tx.Save(entry); err != nil {
				return fmt.Errorf("creating demo entry: %w", err)
			}
		}
		created = true
		return nil
	})
	return created, err
}
