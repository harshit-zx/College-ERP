package config

import (
	"errors"
	"os"

	"github.com/joho/godotenv"
)

type Appconfig struct {
	Serverport string
	DSN        string
	Secret     string
}

func GetEnv() (cfg Appconfig, err error) {

	godotenv.Load()

	httpPort := os.Getenv("HTTP_PORT")

	if len(httpPort) < 1 {
		return Appconfig{}, errors.New("Port Not Enter in env file")
	}

	Dsn := os.Getenv("DSN")

	if len(Dsn) < 1 {
		return Appconfig{}, errors.New("Dsn Not Enter in env file")
	}

	Secret := os.Getenv("SECRET")

	if len(Secret) < 1 {
		return Appconfig{}, errors.New("Secret key not enter in env file")
	}

	return Appconfig{
		Serverport: httpPort,
		DSN:        Dsn,
		Secret:     Secret,
	}, nil

}
