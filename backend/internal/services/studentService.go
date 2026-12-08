package services

import (
	"errors"

	"github.com/harshit-zx/backend/internal/domain"
	"github.com/harshit-zx/backend/internal/dto"
	"github.com/harshit-zx/backend/internal/helper"
	"github.com/harshit-zx/backend/internal/repository"
)

type StudentService struct {
	Repo repository.StudentRepository
	Auth helper.Auth
}

func (s StudentService) Signup(input dto.StudentSignup) (string, error) {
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

func (s StudentService) findUserByEmail(email string) (*domain.Student, error) {
	user, err := s.Repo.FindUser(email)
	return &user, err
}

func (s StudentService) Login(email string, password string) (string, error) {
	user, err := s.findUserByEmail(email)

	if err != nil {
		return "", errors.New("user does not exist")
	}

	err = s.Auth.VerifyPassword(password, user.Password)

	if err != nil {
		return "", err
	}

	token, err := s.Auth.GenerateToken(user.ID, user.Email, user.UserType)

	if err != nil {
		return "", err
	}

	return token, nil
}
