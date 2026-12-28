//go:build !dev

package ui

import (
	"embed"

	"github.com/pocketbase/pocketbase/apis"
)

//go:embed all:dist
var dist embed.FS

var DistDirFS = apis.MustSubFS(dist, "dist")
