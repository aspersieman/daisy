//go:build dev

package ui

import (
	"embed"

	"github.com/pocketbase/pocketbase/apis"
)

//go:embed dev/*
var dist embed.FS

var DistDirFS = apis.MustSubFS(dist, "dev")
