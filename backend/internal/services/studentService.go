package services

import (
	"github.com/harshit-zx/backend/internal/domain"
	"github.com/harshit-zx/backend/internal/dto"
	"github.com/harshit-zx/backend/internal/helper"
	"github.com/harshit-zx/backend/internal/repository"
)

type StudentService struct {
	Repo repository.StudentRepository
	Auth helper.Auth
}

func (s *StudentService) Signup(input dto.StudentSignup) (string, error) {
	hPassword, err := s.Auth.CreateHashedPassword(input.Password)
	if err != nil {
		return "", err
	}

	user, err := s.Repo.CreateUser(domain.Student{
		Email:    input.Email,
		Phone:    input.Phone,
		Password: hPassword,
	})

	if err != nil {
		return "", nil
	}

	return s.Auth.GenerateToken(user.ID, user.Email, user.UserType)

}
