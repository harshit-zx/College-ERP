package dto

type StudentLogin struct {
	Email    string `json:"email"`
	Password string `json:"password"`
}

type StudentSignup struct {
	StudentLogin
	Phone string `json:"phone"`
}
