//go:build dev

package main

import (
	"fmt"

	"github.com/aspersieman/daisy/backend/seed"
	"github.com/pocketbase/pocketbase"
	"github.com/pocketbase/pocketbase/core"
	"github.com/spf13/cobra"
)

func registerDevCommands(app *pocketbase.PocketBase) {
	var reset bool
	cmd := &cobra.Command{
		Use:   "seed",
		Short: "Create a local demo account and sample wellness entries",
		Args:  cobra.NoArgs,
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := app.Bootstrap(); err != nil {
				return err
			}
			if _, err := core.NewMigrationsRunner(app, core.AppMigrations).Up(); err != nil {
				return fmt.Errorf("applying migrations: %w", err)
			}
			created, err := seed.Run(app, reset)
			if err != nil {
				return err
			}
			if created {
				fmt.Printf("Demo data created. Sign in with %s / %s\n", seed.Email, seed.Password)
			} else {
				fmt.Println("Demo account already exists; use pnpm seed:reset to recreate it.")
			}
			return nil
		},
	}
	cmd.Flags().BoolVar(&reset, "reset", false, "delete and recreate the demo account and all its entries")
	app.RootCmd.AddCommand(cmd)
}
