package main

import (
	"fmt"
	"net/http"
)

func main() {
	r, err := http.Get("http://localhost")
	fmt.Println(r, err)
}
