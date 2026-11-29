package handlers

import (
	"github.com/gin-gonic/gin"
	"github.com/harshit-zx/backend/internal/api/rest"
	"github.com/harshit-zx/backend/internal/repository"
	"github.com/harshit-zx/backend/internal/services"
)

type UserHandler struct {
	svc services.StudentService
}

func SetupUserRoutes(rh *rest.RestHandler) {
	router := rh.App

	student_service := services.StudentService{
		Repo: repository.NewStudentRepository(
			rh.DB,
		),
	}
	UserHandler := UserHandler{
		svc: student_service,
	}

	router.POST("/login", UserHandler.Signup)
	router.GET("")
}

func (h *UserHandler) Signup(ctx *gin.Context) {
	h.svc.Login()
}
