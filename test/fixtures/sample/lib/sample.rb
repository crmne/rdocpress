# frozen_string_literal: true

# Sample is a tiny library for testing rdocpress.
#
# Start a chat:
#
#   chat = Sample.chat
#   chat.ask("Hello")
#   Sample::Chat.new(model: "small").with_tool(Sample::Tool).ask("Hi")
module Sample
  VERSION = "1.0.0"

  # Returns a new Chat.
  def self.chat(model: nil)
    Chat.new(model: model)
  end

  # A conversation.
  #
  #   chat = Chat.new
  #   chat.ask "What's up?"
  class Chat
    # The model this chat talks to.
    attr_reader :model

    # Creates a chat with +model+.
    def initialize(model: nil)
      @model = model
      @tools = []
    end

    # Sends +message+ and returns the reply.
    def ask(message)
      complete(message)
    end

    # Adds +tool+, then asks.
    def ask_with(tool, message)
      with_tool(tool).ask(message)
    end

    # Adds +tool+ to the chat.
    def with_tool(tool)
      @tools << tool
      self
    end

    private

    def complete(message)
      Reply.new(message)
    end
  end

  # Something the model can call.
  class Tool
    # Runs the tool.
    def call
    end
  end

  # The model's answer.
  class Reply < Struct.new(:text)
  end
end
