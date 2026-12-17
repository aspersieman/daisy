package migrations

import (
	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
)

func init() {
	m.Register(func(app core.App) error {
		users, err := app.FindCollectionByNameOrId("users")
		if err != nil {
			return err
		}
		// Accounts are provisioned by a superuser until public signup is enabled.
		users.CreateRule = nil
		if err := app.Save(users); err != nil {
			return err
		}

		entries := core.NewBaseCollection("entries")
		own := "@request.auth.id != '' && owner = @request.auth.id"
		create := "@request.auth.id != '' && @request.body.owner = @request.auth.id"
		update := own + " && @request.body.owner:isset = false"
		entries.ListRule, entries.ViewRule, entries.DeleteRule = &own, &own, &own
		entries.CreateRule, entries.UpdateRule = &create, &update
		min, max := 1.0, 10.0
		entries.Fields.Add(
			&core.RelationField{Name: "owner", CollectionId: users.Id, Required: true, MaxSelect: 1, CascadeDelete: true},
			&core.TextField{Name: "day", Required: true, Min: 10, Max: 10, Pattern: `^\d{4}-\d{2}-\d{2}$`},
			&core.NumberField{Name: "rating", Required: true, OnlyInt: true, Min: &min, Max: &max},
			&core.TextField{Name: "note", Max: 10000},
			&core.JSONField{Name: "tags", MaxSize: 8192},
		)
		entries.AddIndex("idx_entries_owner_day", true, "owner, day", "")
		return app.Save(entries)
	}, func(app core.App) error {
		collection, err := app.FindCollectionByNameOrId("entries")
		if err != nil {
			return err
		}
		return app.Delete(collection)
	})
}
