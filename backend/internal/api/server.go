package api

import (
	"log"
	"time"

	"github.com/gin-gonic/gin"
	"github.com/harshit-zx/backend/config"
	"github.com/harshit-zx/backend/internal/api/rest"
	"github.com/harshit-zx/backend/internal/api/rest/handlers"
	"github.com/harshit-zx/backend/internal/helper"
	"gorm.io/driver/postgres"
	"gorm.io/gorm"
)

func StartServer(config config.Appconfig) {
	router := gin.Default()

	db, err := gorm.Open(postgres.New(postgres.Config{
		DSN:                  config.DSN,
		PreferSimpleProtocol: true,
	}), &gorm.Config{})
	if err != nil {
		log.Fatalf("database connection error %v\n", err)
	}

	sqlDB, err := db.DB()

	if err != nil {
		log.Fatalf("sql db error %v\n", err)
	}
	sqlDB.SetMaxOpenConns(10)
	sqlDB.SetMaxIdleConns(10)
	sqlDB.SetConnMaxLifetime(30 * time.Minute)

	auth := helper.SetupAuth(config.Secret)

	resthandler := &rest.RestHandler{
		App:    router,
		DB:     db,
		Secret: auth,
	}
	setupRoutes(resthandler)

	router.Run(config.Serverport)
}

func setupRoutes(rh *rest.RestHandler) {
	handlers.SetupUserRoutes(rh)
}
