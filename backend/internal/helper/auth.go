package helper

import (
	"errors"
	"time"

	"github.com/golang-jwt/jwt/v5"
	"golang.org/x/crypto/bcrypt"
)

type Auth struct {
	Secret string
}

func SetupAuth(s string) Auth {
	return Auth{
		Secret: s,
	}
}

func (a Auth) CreateHashedPassword(p string) (string, error) {
	if len(p) < 6 {
		return "", errors.New("Password Length should be atleast 6 characters long")
	}

	hashP, err := bcrypt.GenerateFromPassword([]byte(p), 10)

	if err != nil {
		return "", errors.New("hash password failed")
	}
	return string(hashP), nil
}

func (a Auth) GenerateToken(id uint, email string, role string) (string, error) {

	if a.Secret == "" {
		return "", errors.New("JWT secret is missing")
	}
	if id == 0 || email == "" || role == "" {
		return "", errors.New("required input are invalid")
	}

	token := jwt.NewWithClaims(jwt.SigningMethodHS256, jwt.MapClaims{
		"user_id": id,
		"email":   email,
		"role":    role,
		"exp":     time.Now().Add(time.Hour * 24 * 30).Unix(),
	})

	tokenStr, err := token.SignedString([]byte(a.Secret))

	if err != nil {
		return "", errors.New("Unabled to Signed the token")
	}

	return tokenStr, nil
}

func (a Auth) VerifyPassword(p string, h string) error {
	if len(p) < 6 {
		return errors.New("password does not match")
	}
	err := bcrypt.CompareHashAndPassword([]byte(h), []byte(p))

	if err != nil {
		return errors.New("password does not match")
	}

	return nil
}
