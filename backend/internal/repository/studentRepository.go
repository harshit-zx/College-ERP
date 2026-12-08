package repository

import (
	"errors"
	"log"

	"github.com/harshit-zx/backend/internal/domain"
	"gorm.io/gorm"
)

type StudentRepository interface {
	CreateUser(input domain.Student) (domain.Student, error)
	FindUser(email string) (domain.Student, error)
}

type studentRepository struct {
	db *gorm.DB
}

func NewStudentRepository(db *gorm.DB) StudentRepository {
	return &studentRepository{
		db: db,
	}
}

func (r studentRepository) CreateUser(input domain.Student) (domain.Student, error) {
	err := r.db.Create(&input).Error

	if err != nil {
		log.Printf("Create user error %v", err)
		return domain.Student{}, errors.New("Failed to create user")
	}
	return input, nil

}

func (r studentRepository) FindUser(email string) (domain.Student, error) {
	var user domain.Student

	err := r.db.First(&user, "email=?", email).Error
	if err != nil {
		log.Printf("Find User Error %v", err)
		return domain.Student{}, errors.New("user does not exist")
	}
	return user, nil
}
