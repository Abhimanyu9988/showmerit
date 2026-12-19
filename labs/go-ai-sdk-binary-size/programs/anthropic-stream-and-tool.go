package main

import (
	"context"
	"fmt"

	"github.com/anthropics/anthropic-sdk-go"
	"github.com/anthropics/anthropic-sdk-go/option"
)

func main() {
	client := anthropic.NewClient(option.WithAPIKey("not-a-key"))
	stream := client.Messages.NewStreaming(context.TODO(), anthropic.MessageNewParams{
		MaxTokens: 1024,
		Messages: []anthropic.MessageParam{
			anthropic.NewUserMessage(anthropic.NewTextBlock("Weather in Ghent?")),
		},
		Model: anthropic.ModelClaudeOpus5_5,
		Tools: []anthropic.ToolUnionParam{anthropic.ToolUnionParamOfTool(anthropic.ToolInputSchemaParam{
			Properties: map[string]any{"city": map[string]string{"type": "string"}},
			Required:   []string{"city"},
		}, "get_weather")},
	})
	message := anthropic.Message{}
	for stream.Next() {
		event := stream.Current()
		if err := message.Accumulate(event); err != nil {
			panic(err)
		}
		switch e := event.AsAny().(type) {
		case anthropic.ContentBlockDeltaEvent:
			switch d := e.Delta.AsAny().(type) {
			case anthropic.TextDelta:
				fmt.Print(d.Text)
			}
		}
	}
	if stream.Err() != nil {
		panic(stream.Err())
	}
	for _, block := range message.Content {
		if b, ok := block.AsAny().(anthropic.ToolUseBlock); ok {
			fmt.Println(b.Name, string(b.Input))
		}
	}
}
