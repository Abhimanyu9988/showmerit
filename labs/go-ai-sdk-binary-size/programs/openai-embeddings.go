package main

import (
	"context"
	"fmt"

	"github.com/openai/openai-go/v3"
	"github.com/openai/openai-go/v3/option"
)

func main() {
	client := openai.NewClient(option.WithAPIKey("not-a-key"))
	res, err := client.Embeddings.New(context.Background(), openai.EmbeddingNewParams{
		Input: openai.EmbeddingNewParamsInputUnion{OfString: openai.String("hello")},
		Model: openai.EmbeddingModelTextEmbedding3Small,
	})
	if err != nil {
		panic(err)
	}
	var vector []float64 = res.Data[0].Embedding
	fmt.Println(len(vector))
}
