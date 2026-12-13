require "test_helper"

class DocumentTemplateTest < ActiveSupport::TestCase
  setup do
    @user = users(:amy_acme)
    @account = accounts(:acme)
    @project = projects(:budget)
  end

  test "a chat uses the project's template first, then its creator's, then the organization's" do
    chat = @user.chats.create!(project: @project, model: ChatModel.default_for(@user))
    organization = upload(@account, :word)
    personal = upload(@user, :word)
    project = upload(@project, :word)

    assert_equal [ project ], DocumentTemplate.for(chat)
    project.destroy
    assert_equal [ personal ], DocumentTemplate.for(chat)
    personal.destroy
    assert_equal [ organization ], DocumentTemplate.for(chat)
    organization.destroy
    assert_empty DocumentTemplate.for(chat)
  end

  test "only the chat's own project, person and organization count" do
    chat = @user.chats.create!(model: ChatModel.default_for(@user))
    upload(@project, :word)
    upload(users(:mike_acme), :word)
    upload(accounts(:globex), :word)

    assert_empty DocumentTemplate.for(chat)
  end

  test "each kind is chosen on its own" do
    chat = @user.chats.create!(project: @project, model: ChatModel.default_for(@user))
    organization_slides = upload(@account, :powerpoint)
    project_document = upload(@project, :word)

    assert_equal [ project_document, organization_slides ], DocumentTemplate.for(chat)
  end

  test "code reads a copy of the template, made once, under its kind's folder" do
    template = upload(@account, :word)

    copy = template.copy_for_code
    assert_equal "templates/word/template.docx", template.path_for_code
    assert_equal template.file.download, copy.join("template.docx").binread
    assert_no_changes -> { copy.join("template.docx").mtime } do
      assert_equal copy, DocumentTemplate.find(template.id).copy_for_code
    end
  end

  test "the bytes decide the kind, whatever the name says" do
    template = DocumentTemplate.upload(@user, office_upload(:powerpoint, filename: "slides.docx"))

    assert template.persisted?
    assert template.powerpoint?
    assert_equal FileText::POWERPOINT, template.file.content_type
  end

  test "a new upload takes the place of the one of the same kind" do
    first = upload(@user, :word)
    second = upload(@user, :word)

    assert_not DocumentTemplate.exists?(first.id)
    assert_equal [ second ], @user.document_templates.to_a
  end

  test "a file with macros is refused" do
    template = DocumentTemplate.upload(@user, office_upload(:word, filename: "report.docx", bytes: macro_word_bytes))

    assert_not template.persisted?
    assert_match "contains macros", template.errors.full_messages.to_sentence
  end

  test "a macro-enabled name is refused before the file is opened" do
    template = DocumentTemplate.upload(@user, office_upload(:word, filename: "report.docm"))

    assert_match "contains macros", template.errors.full_messages.to_sentence
  end

  test "a file that isn't Office is refused" do
    [ file_fixture("invoice.pdf").binread, "PK\x03\x04broken", office_zip("readme.txt" => "hello") ].each do |bytes|
      template = DocumentTemplate.upload(@user, office_upload(:word, filename: "template.docx", bytes: bytes))

      assert_not template.persisted?
      assert_match "isn’t a Word (.docx), Excel (.xlsx) or PowerPoint (.pptx) file", template.errors.full_messages.to_sentence
    end
  end

  test "a file whose macros are only named by a relationship is refused" do
    package = office_parts(office_bytes(:powerpoint))
    package["ppt/custom.dat"] = "VBA"
    add_relationship package, "ppt/_rels/presentation.xml.rels", %(Type="http://schemas.microsoft.com/office/2006/relationships/vbaProject" Target="custom.dat")

    assert_match "contains macros", upload_error(:powerpoint, package)
  end

  test "ActiveX controls and embedded objects are refused" do
    word = office_parts(office_bytes(:word))
    word["word/activeX/activeX1.xml"] = "<ax:ocx xmlns:ax=\"http://schemas.microsoft.com/office/2006/activeX\"/>"
    set_content_type word, "word/activeX/activeX1.xml", "application/vnd.ms-office.activeX+xml"

    slides = office_parts(office_bytes(:powerpoint))
    slides["ppt/embeddings/oleObject1.bin"] = "OLE"
    add_relationship slides, "ppt/slideMasters/_rels/slideMaster1.xml.rels", %(Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/oleObject" Target="../embeddings/oleObject1.bin")

    assert_match "an embedded object", upload_error(:word, word)
    assert_match "an embedded object", upload_error(:powerpoint, slides)
  end

  test "a file that would reach out to another address when opened is refused, a plain link is not" do
    remote = office_parts(office_bytes(:word))
    remote["word/_rels/settings.xml.rels"] = %(<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/attachedTemplate" Target="http://sample.test/template.dotm" TargetMode="External"/></Relationships>)

    linked = office_parts(office_bytes(:powerpoint))
    add_relationship linked, "ppt/slideMasters/_rels/slideMaster1.xml.rels", %(Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink" Target="https://sample.test/" TargetMode="External")

    assert_match "linked to an outside address", upload_error(:word, remote)
    assert_nil upload_error(:powerpoint, linked)
  end

  test "a zip whose parts unpack to more than they claim is refused, and says it is too large" do
    package = office_parts(office_bytes(:powerpoint))
    package["ppt/large.xml"] = "\0" * (DocumentTemplate::Package::MAX_UNPACKED_BYTES + 1)
    lying = office_zip(package).b.gsub([ DocumentTemplate::Package::MAX_UNPACKED_BYTES + 1 ].pack("V"), [ 1_024 ].pack("V"))

    error = upload_error(:powerpoint, lying)
    assert_match "is too large: it unpacks to more than 100 MB.", error
    assert_no_match "isn’t a Word", error
  end

  test "a zip with a part outside the package is refused" do
    package = office_parts(office_bytes(:powerpoint))
    package["../../outside.xml"] = "<x/>"

    assert_match "isn’t a Word (.docx), Excel (.xlsx) or PowerPoint (.pptx) file", upload_error(:powerpoint, package)
  end

  test "a file over 25 MB is refused" do
    template = DocumentTemplate.upload(@user, office_upload(:powerpoint, bytes: "x" * (25.megabytes + 1)))

    assert_match "is too large. The limit is 25 MB", template.errors.full_messages.to_sentence
  end

  test "Office template files are taken as their kind" do
    package = office_parts(office_bytes(:powerpoint))
    set_content_type package, "ppt/presentation.xml", "application/vnd.openxmlformats-officedocument.presentationml.template.main+xml"

    assert DocumentTemplate.upload(@user, office_upload(:powerpoint, filename: "company.potx", bytes: office_zip(package))).powerpoint?
  end

  test "who may change which templates" do
    mike = users(:mike_acme)

    assert @account.templates_editable_by?(@user)
    assert_not @account.templates_editable_by?(mike)
    assert mike.templates_editable_by?(mike)
    assert_not mike.templates_editable_by?(@user)
    assert @project.templates_editable_by?(mike), "its creator"
    assert @project.templates_editable_by?(@user), "an owner"
    assert_not @account.templates_editable_by?(users(:zoe_globex)), "another organization's owner"
    assert_not @project.templates_editable_by?(users(:zoe_globex)), "another organization's owner"
  end

  test "a person sees the organization's, their own and their visible projects' templates" do
    mike = users(:mike_acme)
    visible = [ upload(@account, :word), upload(mike, :word), upload(@project, :word) ]
    upload(@user, :word)
    upload(accounts(:globex), :word)

    assert_equal visible.sort, DocumentTemplate.visible_to(mike).sort
  end

  test "templates go with their project" do
    upload(@project, :word)

    assert_difference -> { DocumentTemplate.count }, -1 do
      @project.destroy
    end
  end

  private
    def upload(owner, kind)
      DocumentTemplate.upload(owner, office_upload(kind)).tap { assert it.persisted?, it.errors.full_messages.to_sentence }
    end

    def upload_error(kind, package)
      bytes = package.is_a?(Hash) ? office_zip(package) : package
      DocumentTemplate.upload(@user, office_upload(kind, bytes: bytes)).errors.full_messages.to_sentence.presence
    end

    def add_relationship(package, name, attributes)
      package[name] = package[name].sub("</Relationships>", %(<Relationship Id="rId900" #{attributes}/></Relationships>))
    end
end
