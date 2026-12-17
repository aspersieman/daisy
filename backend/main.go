package main

import (
	"fmt"
	"log"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/pocketbase/pocketbase"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/plugins/migratecmd"

	_ "github.com/aspersieman/daisy/backend/migrations"
	"github.com/aspersieman/daisy/backend/ui"
)

func main() {
	app := pocketbase.New()
	migratecmd.MustRegister(app, app.RootCmd, migratecmd.Config{})
	registerDevCommands(app)
	app.OnRecordValidate("entries").BindFunc(func(e *core.RecordEvent) error {
		if _, err := time.Parse("2006-01-02", e.Record.GetString("day")); err != nil {
			return fmt.Errorf("day must be a valid calendar date")
		}
		var tags []string
		if e.Record.GetRaw("tags") == nil {
			e.Record.Set("tags", []string{})
		}
		if err := e.Record.UnmarshalJSONField("tags", &tags); err != nil {
			return fmt.Errorf("tags must be an array of strings")
		}
		if len(tags) > 50 {
			return fmt.Errorf("at most 50 tags are allowed")
		}
		seen := map[string]bool{}
		for i, tag := range tags {
			tag = strings.TrimSpace(tag)
			key := strings.ToLower(tag)
			if tag == "" || utf8.RuneCountInString(tag) > 60 || seen[key] {
				return fmt.Errorf("tags must be unique, nonempty, and at most 60 characters")
			}
			seen[key] = true
			tags[i] = tag
		}
		e.Record.Set("tags", tags)
		return e.Next()
	})
	app.OnServe().BindFunc(func(e *core.ServeEvent) error {
		e.Router.GET("/{path...}", apis.Static(ui.DistDirFS, true)).
			BindFunc(func(e *core.RequestEvent) error {
				e.Response.Header().Set("Cache-Control", "no-cache")
				return e.Next()
			}).Bind(apis.Gzip())
		return e.Next()
	})
	if err := app.Start(); err != nil {
		log.Fatal(err)
	}
}
