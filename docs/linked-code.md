# Linked code

In code examples and in each method's source, rdocpress links class and method names to their documentation, so a reader can go from an example to the method it calls. It resolves names through RDoc's store, the same index the API pages are built from.

## What it links

- **Constants and constant paths**, resolved from the class the example documents: `RubyLLM::Chat`, `Chat` and `::Chat` all find the same page.
- **Methods called on a class**: `RubyLLM.chat`, `Chat.new`.
- **Methods called on what a method returns.** rdocpress reads the return type from the method's RBS signature, in an inline `#:` comment or a `sig/` file. Without a signature, it reads the method's source when it ends in `self` or `SomeClass.new(...)`.
- **Methods called on local variables** assigned that way: in `chat = RubyLLM.chat; chat.ask "Hi"`, both `chat` and `ask` link.
- **On a class's own page**, methods called on a variable named after the class: `chat.ask` in `Chat`'s docs.
- **In a method's source**, the other methods of the same class.

```ruby
config = Rdocpress::Config.load(".rdocpress.yml")
config.section("footer")
```

Here `Rdocpress::Config` links to its class page, `load` to the class method, and `section` to the instance method, because `load`'s RBS signature says it returns a `Config`.

## What it leaves alone

A name it cannot resolve stays plain text. rdocpress never guesses between two classes that have a method of the same name, so a link always goes where the code goes.

Give a method an RBS signature, a `#:` line in its comment, to make what it returns known:

```ruby
# Starts a conversation with the given model.
#: (?model: String) -> Chat
def self.chat(model: nil)
  Chat.new(model: model)
end
```

## Names in prose

RDoc links class names that appear in prose by itself. To keep a word that matches a class name (often the project's own name) from becoming a link everywhere, list it in `.rdoc_options`:

```yaml title=".rdoc_options"
autolink_excluded_words: [MyProject]
```
