package repository

import (
	"gorm.io/gorm"
)

type StudentRepository interface {
	CreateUser()
}

type studentRepository struct {
	db *gorm.DB
}

func NewStudentRepository(db *gorm.DB) StudentRepository {
	return &studentRepository{
		db: db,
	}
}

func (r studentRepository) CreateUser() {

}
