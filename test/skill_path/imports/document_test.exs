defmodule SkillPath.Imports.DocumentTest do
  use ExUnit.Case, async: true

  alias SkillPath.Imports.Document

  @moduletag :tmp_dir

  defp write(dir, name, content) do
    path = Path.join(dir, name)
    File.write!(path, content)
    path
  end

  defp docx(dir, name, xml, extra \\ []) do
    path = Path.join(dir, name)
    files = [{~c"[Content_Types].xml", "<Types/>"}, {~c"word/document.xml", xml} | extra]
    {:ok, _} = :zip.create(String.to_charlist(path), files)
    path
  end

  # A one-page PDF with the text "Elixir and PostgreSQL". Offsets in the
  # xref table are not exact; pdftotext repairs them, as it does for many
  # real-world files.
  @pdf """
  %PDF-1.4
  1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj
  2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj
  3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 300 100] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >> endobj
  4 0 obj << /Length 52 >> stream
  BT /F1 12 Tf 10 50 Td (Elixir and PostgreSQL) Tj ET
  endstream endobj
  5 0 obj << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> endobj
  trailer << /Root 1 0 R >>
  %%EOF
  """

  describe "read/2" do
    test "plain text and markdown", %{tmp_dir: dir} do
      assert {:ok, %{kind: :text, text: "I use Elixir."}} =
               Document.read(write(dir, "a.txt", "I use Elixir.\n"), "about.txt")

      assert {:ok, %{kind: :text}} = Document.read(write(dir, "b.md", "# CV\nRust"), "cv.md")
    end

    test "a skills CSV is read as rows", %{tmp_dir: dir} do
      path = write(dir, "s.csv", "skill,level\nPostgreSQL,advanced\n\"Node.js\", intermediate\n")

      assert {:ok, %{kind: :csv, rows: [["skill", "level"], ["PostgreSQL", "advanced"], ["Node.js", "intermediate"]]}} =
               Document.read(path, "skills.csv")
    end

    test "a Word document's paragraphs, without markup", %{tmp_dir: dir} do
      xml =
        ~s(<w:document><w:body><w:p><w:r><w:t>Senior engineer</w:t></w:r></w:p><w:p><w:r><w:t>Go &amp; Rust</w:t></w:r></w:p></w:body></w:document>)

      assert {:ok, %{kind: :text, text: "Senior engineer\nGo & Rust"}} =
               Document.read(docx(dir, "cv.docx", xml), "cv.docx")
    end

    @tag :pdftotext
    test "a PDF's text", %{tmp_dir: dir} do
      assert {:ok, %{kind: :text, text: text}} = Document.read(write(dir, "cv.pdf", @pdf), "cv.pdf")
      assert text =~ "Elixir and PostgreSQL"
    end

    test "long text is cut to the cap", %{tmp_dir: dir} do
      path = write(dir, "long.txt", String.duplicate("word ", 10_000))
      assert {:ok, %{text: text, truncated?: true}} = Document.read(path, "long.txt")
      assert String.length(text) <= Document.max_chars()
    end
  end

  describe "read/2 edge cases and attacks" do
    test "the content decides the type, not the file name", %{tmp_dir: dir} do
      assert {:error, message} = Document.read(write(dir, "x.pdf", "not a pdf at all"), "cv.pdf")
      assert message =~ "isn't a PDF"
      assert {:error, _} = Document.read(write(dir, "x.docx", "plain text"), "cv.docx")
    end

    test "binary data in a text file is refused", %{tmp_dir: dir} do
      assert {:error, message} = Document.read(write(dir, "x.txt", <<0, 1, 2, 255, 254>>), "notes.txt")
      assert message =~ "not readable text"
    end

    test "unknown file types are refused", %{tmp_dir: dir} do
      assert {:error, message} = Document.read(write(dir, "x.exe", "MZ"), "setup.exe")
      assert message =~ "PDF, Word (.docx), text or CSV"
    end

    test "empty files say so", %{tmp_dir: dir} do
      assert {:error, message} = Document.read(write(dir, "e.txt", "  \n"), "empty.txt")
      assert message =~ "empty"
    end

    test "a Word file that would unpack to a huge size is refused (zip bomb)", %{tmp_dir: dir} do
      huge = String.duplicate("A", Document.max_unpacked_bytes() + 1)
      path = docx(dir, "bomb.docx", "<w:p><w:t>hi</w:t></w:p>", [{~c"word/media/big.bin", huge}])
      assert {:error, message} = Document.read(path, "bomb.docx")
      assert message =~ "too large"
    end

    test "a zip without a Word document inside is refused", %{tmp_dir: dir} do
      path = Path.join(dir, "fake.docx")
      {:ok, _} = :zip.create(String.to_charlist(path), [{~c"evil.sh", "rm -rf /"}])
      assert {:error, _} = Document.read(path, "fake.docx")
    end

    test "a file name with a path in it is only used as a label", %{tmp_dir: dir} do
      assert {:ok, %{name: "passwd.txt"}} = Document.read(write(dir, "ok.txt", "Elixir"), "../../etc/passwd.txt")
    end
  end
end
