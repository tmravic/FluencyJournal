require "rails_helper"

RSpec.describe AiOutput, type: :model do
  def assistant_records(raw_response)
    group = Group.create!(name: "Blank change group")
    user = User.create!(
      email_address: "blank-change-#{SecureRandom.hex(4)}@example.com",
      password: "password",
      original_language: "English",
      learning_language: "Japanese",
      group: group
    )
    journal = Journal.create!(title: "Blank change", user: user, group: group, last_interval: 1)
    prompt = EntryPrompt.create!(
      raw_prompt: "Original Language: The story of Harry Potter still works if Malfoy were a girl.",
      sent_role_prompt: "role",
      base_content: "The story of Harry Potter still works if Malfoy were a girl.",
      user_generated_content: "Japanese",
      ai_model: "grok-4-fast-non-reasoning",
      uuid: SecureRandom.uuid
    )
    query = AiQuery.create!(
      raw_response: raw_response,
      change_count: query_change_count(raw_response, prompt),
      prompt: prompt,
      journal: journal,
      prompt_tokens: 647,
      completion_tokens: 61,
      total_tokens: 708
    )
    [ user, prompt, query ]
  end

  def query_change_count(raw_response, prompt)
    AiQuery.new(raw_response: raw_response).count_changes(prompt.change_keyword)
  end

  let(:blank_change_body) do
    {
      "change_1" => {
        "content" => "",
        "explanation_en" => "Original English entry translated directly into natural Japanese diary style."
      },
      "corrected_text" => "ハリーポッターの話は、マルフォイが女の子でも成立すると思う"
    }.to_json
  end

  describe "a blank change line" do
    it "skips the empty change and still stores the corrected sentence" do
      user, prompt, query = assistant_records(blank_change_body)
      service = XAiService.new

      expect {
        service.create_ai_outputs_for_each_change(query, prompt, user)
        service.create_ai_output_for_corrected_text(query, prompt, user)
      }.not_to raise_error

      identifiers = query.ai_outputs.pluck(:identifier)
      expect(identifiers).to eq([ "corrected_text" ])
      expect(query.ai_outputs.first.content).to include("ハリーポッターの話は、マルフォイが女の子でも成立すると思う")
    end

    it "does not call first on the missing sides" do
      user, _prompt, query = assistant_records(blank_change_body)
      output = query.ai_outputs.build(made_note: false, identifier: "1")

      expect(output.assemble_content("change_", user)).to be_nil
    end
  end

  describe "related empty bodies" do
    it "skips a whitespace change and a missing content key" do
      user, prompt, query = assistant_records(
        {
          "change_1" => { "content" => "   ", "explanation_en" => "Spaces." },
          "change_2" => { "explanation_en" => "No content key." },
          "corrected_text" => "文"
        }.to_json
      )
      service = XAiService.new
      service.create_ai_outputs_for_each_change(query, prompt, user)
      service.create_ai_output_for_corrected_text(query, prompt, user)

      expect(query.ai_outputs.pluck(:identifier)).to eq([ "corrected_text" ])
    end

    it "skips a change whose content has no text and still saves a real change" do
      user, prompt, query = assistant_records(
        {
          "change_1" => { "content" => { "note" => "" }, "explanation_en" => "Empty hash." },
          "change_2" => { "content" => "小さい針 → マイクロニードル", "explanation_en" => "Use the usual word." },
          "corrected_text" => "直した文"
        }.to_json
      )
      service = XAiService.new
      service.create_ai_outputs_for_each_change(query, prompt, user)

      expect(query.ai_outputs.pluck(:identifier)).to eq([ "2" ])
      expect(query.ai_outputs.first.content).to include("小さい針").and include("マイクロニードル")
    end

    it "does not raise when the body is not an object" do
      user, prompt, query = assistant_records("not json")
      service = XAiService.new

      expect {
        service.create_ai_outputs_for_each_change(query, prompt, user)
        service.create_ai_output_for_corrected_text(query, prompt, user)
      }.not_to raise_error

      expect(query.ai_outputs).to be_empty
    end
  end

  describe "a change line with nothing to show" do
    it "leaves no unsaved card on the query's association" do
      user, prompt, query = assistant_records(
        { "change_1" => { "content" => "", "explanation_en" => "Blank." },
          "change_2" => { "content" => "A → B", "explanation_en" => "Kept." } }.to_json
      )
      XAiService.new.create_ai_outputs_for_each_change(query, prompt, user)

      expect(query.ai_outputs.to_a.map(&:identifier)).to eq([ "2" ])
      expect(query.ai_outputs.to_a).to all(be_persisted)
    end
  end

  describe "a corrected_japanese body" do
    let(:corrected_japanese_body) do
      {
        "change_1" => { "content" => "小さい針 → マイクロニードル", "explanation_en" => "Use the usual word." },
        "corrected_japanese" => "マイクロニードルの施術を受けました。"
      }.to_json
    end

    it "stores the corrected sentence card and puts the sentence on each change card" do
      user, prompt, query = assistant_records(corrected_japanese_body)
      service = XAiService.new
      service.create_ai_outputs_for_each_change(query, prompt, user)
      service.create_ai_output_for_corrected_text(query, prompt, user)

      expect(query.ai_outputs.pluck(:identifier)).to contain_exactly("1", "corrected_text")
      expect(query.ai_outputs.find_by(identifier: "corrected_text").content)
        .to include("マイクロニードルの施術を受けました。")
      expect(query.ai_outputs.find_by(identifier: "1").content)
        .to start_with("マイクロニードルの施術を受けました。")
    end
  end

  describe "#spoken_text" do
    let(:spoken_body) do
      {
        "change_3" => {
          "content" => "人は貨幣をアクセスできなくなったりする → 人が現金にアクセスできなくなったりする",
          "explanation_en" => "Corrected '貨幣' to '現金' and fixed the verb structure to 'アクセスできなくなったり'."
        },
        "corrected_text" => "もう一つの心配なのは、人が現金にアクセスできなくなったりする。"
      }.to_json
    end

    it "reads the whole change card, not the stored corrected paragraph" do
      user, prompt, query = assistant_records(spoken_body)
      output = query.ai_outputs.build(identifier: "3", made_note: false)
      output.content = output.assemble_content(prompt.change_keyword, user)
      output.save!

      expect(output.content).to start_with("もう一つの心配なのは、人が現金にアクセスできなくなったりする。")
      expect(output.spoken_text).to eq(<<~TEXT.strip)
        人は貨幣をアクセスできなくなったりする
        人が現金にアクセスできなくなったりする
        (Corrected '貨幣' to '現金' and fixed the verb structure to 'アクセスできなくなったり'.)
      TEXT
      expect(output.spoken_text).not_to include("もう一つの心配なのは、人が現金にアクセスできなくなったりする。")
    end

    it "reads the corrected sentence shown on that card" do
      _user, _prompt, query = assistant_records(spoken_body)
      output = query.ai_outputs.create!(
        identifier: "corrected_text",
        content: "元の文\n↓\nもう一つの心配なのは、人が現金にアクセスできなくなったりする。",
        made_note: false
      )

      expect(output.spoken_text).to eq("もう一つの心配なのは、人が現金にアクセスできなくなったりする。")
    end

    it "keeps a followup answer, including its note" do
      user, _prompt, query = assistant_records(
        { "answer_1" => { "content" => "願い (ねが)い", "explanation_en" => "wish" } }.to_json
      )
      prompt = FreeQuestionPrompt.create!(
        raw_prompt: "followup",
        sent_role_prompt: "role",
        ai_model: Prompt::DEFAULT_MODEL,
        uuid: SecureRandom.uuid
      )
      query.update!(prompt: prompt)
      output = query.ai_outputs.build(identifier: "1", made_note: false)
      output.content = output.assemble_content(prompt.change_keyword, user)

      expect(output.spoken_text).to eq("願い (ねが)い\n(wish)")
    end
  end
end
