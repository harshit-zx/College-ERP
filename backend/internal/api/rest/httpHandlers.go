package rest

import (
	"github.com/gin-gonic/gin"
	"github.com/harshit-zx/backend/internal/helper"
	"gorm.io/gorm"
)

type RestHandler struct {
	App    *gin.Engine
	DB     *gorm.DB
	Secret helper.Auth
}
