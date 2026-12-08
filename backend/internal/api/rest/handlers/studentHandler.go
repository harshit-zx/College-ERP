package handlers

import (
	"log"
	"net/http"

	"github.com/gin-gonic/gin"
	"github.com/harshit-zx/backend/internal/api/rest"
	"github.com/harshit-zx/backend/internal/dto"
	"github.com/harshit-zx/backend/internal/repository"
	"github.com/harshit-zx/backend/internal/services"
)

type UserHandler struct {
	svc services.StudentService
}

func SetupUserRoutes(rh *rest.RestHandler) {
	router := rh.App

	student_service := services.StudentService{
		Repo: repository.NewStudentRepository(rh.DB),
		Auth: rh.Secret,
	}
	UserHandler := UserHandler{
		svc: student_service,
	}

	pubRoutes := router.Group("/users")

	pubRoutes.POST("/register", UserHandler.Register)
	pubRoutes.POST("/login", UserHandler.login)
}

func (h *UserHandler) Register(ctx *gin.Context) {
	user := dto.StudentSignup{}

	err := ctx.ShouldBindJSON(&user)

	if err != nil {
		ctx.JSON(http.StatusBadRequest, gin.H{
			"message": "please provide valid input",
		})
		return
	}

	token, err := h.svc.Signup(user)

	if err != nil {
		log.Println(err)
		ctx.JSON(http.StatusInternalServerError, gin.H{
			"message": "error on signup",
		})
		return
	}

	ctx.JSON(http.StatusOK, gin.H{
		"status":  "success",
		"message": token,
	})
}

func (h *UserHandler) login(ctx *gin.Context) {
	LoginInput := dto.StudentLogin{}

	err := ctx.ShouldBindJSON(&LoginInput)

	if err != nil {
		ctx.JSON(http.StatusBadRequest, gin.H{
			"message": "please provide valid input",
		})

		return
	}

	token, err := h.svc.Login(LoginInput.Email, LoginInput.Password)

	if err != nil {
		ctx.JSON(http.StatusUnauthorized, gin.H{
			"message": "please provide correct user id and password",
		})

		return
	}

	ctx.JSON(http.StatusOK, gin.H{
		"message": "Login",
		"token":   token,
	})
}
