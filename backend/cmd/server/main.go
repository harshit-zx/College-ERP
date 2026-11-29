package main

import (
	"log"

	"github.com/harshit-zx/backend/config"
	"github.com/harshit-zx/backend/internal/api"
)

func main() {

	cfg, err := config.GetEnv()

	if err != nil {
		log.Fatalf("config file is not loaded properly %v\n", err)
	}

	log.Printf("Config loaded: %+v", cfg)

	api.StartServer(cfg)
}
