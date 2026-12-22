// The first example of the SDK's own README.
package main

import (
	"context"

	"github.com/openai/openai-go/v3"
	"github.com/openai/openai-go/v3/option"
	"github.com/openai/openai-go/v3/responses"
)

func main() {
	client := openai.NewClient(option.WithAPIKey("not-a-key"))
	resp, err := client.Responses.New(context.Background(), responses.ResponseNewParams{
		Input: responses.ResponseNewParamsInputUnion{OfString: openai.String("Write me a haiku about computers")},
		Model: openai.ChatModelGPT6_2Sol,
	})
	if err != nil {
		panic(err)
	}
	println(resp.OutputText())
}
