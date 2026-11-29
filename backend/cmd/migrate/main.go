package main

import (
	"log"

	"github.com/harshit-zx/backend/config"
	"github.com/harshit-zx/backend/internal/domain"
	"gorm.io/driver/postgres"
	"gorm.io/gorm"
)

func main() {
	cfg, err := config.GetEnv()
	if err != nil {
		log.Fatal(err)
	}
	db, err := gorm.Open(postgres.Open(cfg.DSN), &gorm.Config{})
	if err != nil {
		log.Fatal(err)
	}
	if err := db.AutoMigrate(&domain.Student{}); err != nil {
		log.Fatal(err)
	}
	log.Println("migration done")
}
