//go:build !dev

package main

import "github.com/pocketbase/pocketbase"

func registerDevCommands(_ *pocketbase.PocketBase) {}
