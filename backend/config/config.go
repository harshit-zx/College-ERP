package config

import (
	"errors"
	"os"

	"github.com/joho/godotenv"
)

type Appconfig struct {
	Serverport string
	DSN        string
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

	return Appconfig{
		Serverport: httpPort,
		DSN:        Dsn,
	}, nil

}
