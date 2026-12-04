defmodule SkillPath.Imports.Document do
  @moduledoc """
  Reads an uploaded file into text (or CSV rows) for onboarding.

  Uploaded files are untrusted, so:

  * the file's **content** decides its type (PDF and Word by their magic
    bytes, text by being valid UTF-8 without NUL bytes); the extension only
    says which reader to try, and a mismatch is refused;
  * PDFs are read by `pdftotext` (Poppler), called with an argument list
    (no shell), a page limit and a timeout;
  * Word files are read in memory, and only `word/document.xml`; a file
    whose entries would unpack past `max_unpacked_bytes/0` is refused
    before anything is unpacked (zip bombs);
  * text is capped at `max_chars/0`; the file name is used as a label only.

  Nothing is written to disk or stored: LiveView deletes the upload once
  it is read.
  """

  @max_chars 20_000
  @max_unpacked_bytes 20_000_000
  @pdf_pages 30
  @pdf_timeout 15_000

  @type result :: %{
          name: String.t(),
          kind: :text | :csv,
          text: String.t(),
          rows: [[String.t()]],
          truncated?: boolean()
        }

  @doc "The most characters kept from one file."
  @spec max_chars() :: pos_integer()
  def max_chars, do: @max_chars

  @doc "The most bytes a Word file may unpack to."
  @spec max_unpacked_bytes() :: pos_integer()
  def max_unpacked_bytes, do: @max_unpacked_bytes

  @doc "Reads the file at `path`, uploaded as `client_name`."
  @spec read(Path.t(), String.t()) :: {:ok, result()} | {:error, String.t()}
  def read(path, client_name) do
    name = Path.basename(client_name)

    with {:ok, kind} <- kind(name),
         {:ok, text} <- extract(kind, path, name) do
      finish(kind, name, text)
    end
  end

  defp kind(name) do
    case name |> Path.extname() |> String.downcase() do
      ".pdf" -> {:ok, :pdf}
      ".docx" -> {:ok, :docx}
      ext when ext in [".txt", ".md", ".markdown", ".text"] -> {:ok, :text}
      ".csv" -> {:ok, :csv}
      _other -> {:error, "#{name}: only PDF, Word (.docx), text or CSV files can be read."}
    end
  end

  defp extract(:pdf, path, name) do
    with {:ok, "%PDF-"} <- path |> head(5) |> magic("%PDF-", name, "isn't a PDF"),
         do: pdf_text(path, name)
  end

  defp extract(:docx, path, name) do
    with {:ok, _} <- path |> head(4) |> magic(<<"PK", 3, 4>>, name, "isn't a Word document"),
         do: docx_text(path, name)
  end

  # `path` is the temporary file LiveView created for the upload, never a
  # name the user typed (that is `name`, a label only).
  # sobelow_skip ["Traversal.FileModule"]
  defp extract(_text_or_csv, path, name) do
    text = File.read!(path)

    if String.valid?(text) and not String.contains?(text, <<0>>),
      do: {:ok, text},
      else: {:error, "#{name} is not readable text. Save it as UTF-8 text, or upload a PDF or Word file."}
  end

  # sobelow_skip ["Traversal.FileModule"]
  defp head(path, bytes) do
    File.open!(path, [:read, :binary], &IO.binread(&1, bytes))
  end

  defp magic(expected, expected, _name, _message), do: {:ok, expected}
  defp magic(_got, _expected, name, message), do: {:error, "#{name} #{message}, though its name says so."}

  # sobelow_skip ["CI.System"]
  defp pdf_text(path, name) do
    task =
      Task.async(fn ->
        System.cmd("pdftotext", ["-q", "-l", "#{@pdf_pages}", "-enc", "UTF-8", path, "-"], stderr_to_stdout: false)
      end)

    case Task.yield(task, @pdf_timeout) || Task.shutdown(task, :brutal_kill) do
      {:ok, {text, 0}} -> {:ok, text}
      {:ok, {_text, _status}} -> {:error, "#{name} could not be read as a PDF. Paste its text instead."}
      nil -> {:error, "#{name} took too long to read. Paste its text instead."}
    end
  rescue
    ErlangError -> {:error, "Reading PDFs needs Poppler (brew install poppler). Paste the text of #{name} instead."}
  end

  # The unpacked size is checked against the cap before anything is
  # unpacked, and only word/document.xml is extracted, into memory.
  # sobelow_skip ["DOS.Zip"]
  defp docx_text(path, name) do
    charpath = String.to_charlist(path)

    with {:ok, entries} <- :zip.list_dir(charpath),
         :ok <- unpacked_size_ok(entries, name),
         {:ok, [{_, xml}]} <- :zip.unzip(charpath, [:memory, file_list: [~c"word/document.xml"]]) do
      {:ok, xml_text(xml)}
    else
      {:error, message} when is_binary(message) -> {:error, message}
      _other -> {:error, "#{name} isn't a Word document we can read. Save it as .docx or PDF."}
    end
  end

  defp unpacked_size_ok(entries, name) do
    # elem 1 of the entry's file info is its unpacked size.
    total = Enum.sum(for {:zip_file, _name, info, _comment, _offset, _size} <- entries, do: elem(info, 1))
    if total > @max_unpacked_bytes, do: {:error, "#{name} is too large once unpacked."}, else: :ok
  end

  # Paragraph ends become newlines, every other tag goes, entities are decoded.
  defp xml_text(xml) do
    xml
    |> String.replace(~r{</w:p>|<w:br\s*/>}, "\n")
    |> String.replace(~r{<[^>]*>}, "")
    |> String.replace(["&lt;", "&gt;", "&quot;", "&apos;", "&amp;"], fn
      "&lt;" -> "<"
      "&gt;" -> ">"
      "&quot;" -> "\""
      "&apos;" -> "'"
      "&amp;" -> "&"
    end)
  end

  defp finish(kind, name, text) do
    text = text |> String.replace("\r\n", "\n") |> String.trim()
    truncated? = String.length(text) > @max_chars
    text = String.slice(text, 0, @max_chars)

    cond do
      text == "" -> {:error, "#{name} is empty, or its text can't be read (a scanned PDF has none)."}
      kind == :csv -> {:ok, %{name: name, kind: :csv, text: text, rows: csv_rows(text), truncated?: truncated?}}
      true -> {:ok, %{name: name, kind: :text, text: text, rows: [], truncated?: truncated?}}
    end
  end

  # Simple CSV: comma separated, optional double quotes around a field.
  defp csv_rows(text) do
    for line <- String.split(text, "\n"),
        do: line |> String.split(",") |> Enum.map(&(&1 |> String.trim() |> String.trim("\"") |> String.trim()))
  end
end
