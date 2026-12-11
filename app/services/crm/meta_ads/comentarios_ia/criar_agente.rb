# Cuidar dos comentários (#3306): cria o agente que só responde comentários e, quando a pessoa já pode ligar dali, põe ele no
# post ou anúncio, respondendo só no próprio comentário. Tudo ou nada: o que falhar não deixa agente criado pela metade.
#
# O que a pessoa contou é a instrução do agente (pode ser vazia: ele responde com o que o post diz). O arquivo vira material
# dele, como o da página do agente, e é lido em segundo plano.
class Crm::MetaAds::ComentariosIa::CriarAgente
  TIPOS = (Autonomia::Agents::Source::SOURCE_TYPES - ['link', Autonomia::Agents::Source::FOTO]).freeze

  # Segundos para ler o arquivo do ensaio, que é lido na requisição (o rack-timeout de produção corta em 15).
  PRAZO_DO_ARQUIVO = 8

  # O upload, com a forma que os leitores da base usam (Processors::Base): nada é gravado para ler.
  Enviado = Struct.new(:upload) do
    def attached?
      true
    end

    # Com bloco, em pedaços (Processors::Base#with_tempfile).
    def download(&)
      upload.rewind
      block_given? ? Autonomia::Agents::Knowledge::Processors::Base.em_pedacos(upload, &) : upload.read
    ensure
      upload.rewind
    end
  end
  Fonte = Struct.new(:file, :reference, :source_type, :account)

  def self.tipo(upload)
    File.extname(upload.original_filename.to_s).delete_prefix('.').downcase
  end

  # O agente ainda não gravado. O mesmo no ensaio e na criação, para a resposta que a pessoa viu ser a que vai sair. Como o
  # agente escrito à mão (AgentsController): a instrução é do dono e o andaime é o do modo manual.
  def self.montar(account:, user:, texto:, nome: '')
    papel = { 'papel' => Autonomia::Agents::Agent::PAPEL_COMENTARIOS,
              'base' => Autonomia::Agents::PromptParts::SegmentoDoAgente.marca(account) }.compact
    Autonomia::Agents::Agent.new(
      account: account, created_by: user, name: nome.strip, agent_type: 'custom', mode: :manual, actuation: :external, status: :active,
      enabled: true, instruction: texto.strip.presence, config: papel,
      scaffold: Api::V1::Accounts::Autonomia::AgentsController::MANUAL_SCAFFOLD
    )
  end

  # O texto do arquivo, para o ensaio antes de criar, até onde ele usa. nil quando não dá para ler na hora (o PDF só de
  # imagem, o arquivo com defeito ou grande demais para o prazo): depois de criado, a base tenta com calma, e a página do
  # agente diz se não conseguiu.
  def self.texto(upload, account)
    fonte = Fonte.new(Enviado.new(upload), upload.original_filename, tipo(upload), account)
    processadores = Autonomia::Agents::Knowledge::Processors
    leitor = fonte.source_type == 'pdf' ? processadores::Pdf.new(fonte, ocr: false) : processadores::Dispatcher.for(fonte)
    texto = Timeout.timeout(PRAZO_DO_ARQUIVO) { leitor.extract }
    texto.to_s.strip.first(Autonomia::Agents::Config::MAX_DOCUMENT_CHARS).presence
  rescue StandardError => e
    Rails.logger.warn("[comentarios_ia] arquivo do ensaio nao lido account=#{account.id} tipo=#{tipo(upload)} #{e.class.name}")
    nil
  end

  # agente: o Autonomia::Agents::Agent ainda não gravado.
  def initialize(agente:, arquivo: nil)
    @agente = agente
    @arquivo = arquivo
  end

  # painel: o do post ou anúncio (Painel), para já ligar; nil só cria. assunto_proibido: nil deixa o que o dono já escreveu.
  def call(painel: nil, assunto_proibido: nil)
    material = ActiveRecord::Base.transaction do
      @agente.save!(context: %i[create ativacao])
      ligar!(painel, assunto_proibido) if painel
      guardar_arquivo! if @arquivo
    end
    Autonomia::Agents::Knowledge::IngestJob.perform_later(material.id) if material
    registrar_versao
    @agente
  end

  private

  # O cuidado que já existia guarda a mensagem e as frases do privado, para quando a pessoa quiser voltar a ele.
  def ligar!(painel, assunto_proibido)
    antes = painel.cuidado
    painel.salvar!(message: antes&.message, para_quem: antes&.para_quem, phrases: antes&.phrases, status: 'on',
                   user: @agente.created_by, escrita: { assunto_proibido: assunto_proibido }.compact,
                   quem: { modes: [Crm::MetaAdsCommentCare::NO_COMENTARIO], agent_id: @agente.id })
  end

  def guardar_arquivo!
    material = @agente.sources.new(account: @agente.account, kind: 'knowledge', source_type: self.class.tipo(@arquivo),
                                   reference: @arquivo.original_filename, byte_size: @arquivo.size, mime: @arquivo.content_type)
    material.file.attach(@arquivo)
    material.tap(&:save!)
  end

  # Como no agente criado à mão (AgentsController): o histórico é auditoria, e falhar nele não desfaz o agente criado.
  def registrar_versao
    return if @agente.instruction.blank?

    @agente.record_instruction_version!(reason: 'manual_edit', created_by: @agente.created_by)
  rescue StandardError => e
    Rails.logger.error("[comentarios_ia] versao da instrucao nao gravada agent=#{@agente.id}: #{e.class.name}")
  end
end
