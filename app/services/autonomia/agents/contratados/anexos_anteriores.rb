# OS ANEXOS ANTERIORES DA CONVERSA para o contratado que os pede (`rele_anexos` no catálogo, #3273). O cliente manda a
# apólice num turno e só no seguinte dá o CPF e a placa; sem isto, o agente esquecia a apólice depois do turno em que ela
# chegou (classe de bônus, seguradora anterior e coberturas viravam perguntas de novo).
#
# Mesmo mecanismo da leitura do especialista da Lia (`Specialists::Materia#anteriores`), em arquivo próprio: a Lia não é
# tocada. Só mensagens PÚBLICAS do CLIENTE (`incoming`) anteriores à que abriu o turno, nunca nota privada, outra
# conversa nem a que ele apagou (ela guarda o anexo), sob o MESMO desligamento de mídia do turno (`Config.operate_media_enabled?`):
# - documentos (PDF, Word, planilha e os outros que o turno lê, #3991): até MAX_DOCUMENTOS legíveis em até TENTATIVAS
#   extrações, sem repetir o conteúdo que o turno já leu, cada um com
#   a data em que o cliente o mandou (`enviado_em`), somando no máximo TETO_DE_CARACTERES. Antes E depois da cotação: a
#   apólice segue valendo para recotar e para responder sobre a cobertura anterior;
# - fotos: até MAX_FOTOS, só enquanto a conversa não tem cotação de auto DESTE agente. Depois da cotação, o que a foto da
#   apólice trouxe está no estado (`CotacaoDeAuto`), e reenviar a imagem a cada turno só custaria tokens.
# As transcrições passam como vieram: a resposta por voz depende só do áudio deste turno.
class Autonomia::Agents::Contratados::AnexosAnteriores
  # Quantos ANEXOS anteriores do cliente considerar, do mais recente ao mais antigo (a mesma janela da Materia).
  JANELA = 32
  MAX_DOCUMENTOS = 3
  # Cada tentativa baixa e lê um PDF: é o teto da espera do cliente quando os mais recentes são escaneados sem texto.
  TENTATIVAS = 6
  MAX_FOTOS = 2
  # Os PDFs anteriores entram em TODA ida ao modelo pelo resto da conversa (até 3 rodadas por turno), pagos com a chave da
  # conta: o texto somado deles tem teto (o de um documento do turno, `Config::MAX_DOCUMENT_CHARS`). O que passa corta o
  # último documento; os seguintes não entram.
  TETO_DE_CARACTERES = 40_000
  # O que a busca dos anexos e a leitura dos blobs podem levantar. O extrator (`MessageMedia`) já trata as falhas dele.
  FALHAS_DA_LEITURA = [ActiveRecord::ActiveRecordError, ActiveStorage::FileNotFoundError, ActiveStorage::IntegrityError].freeze

  # -> um `MessageMedia::Result` NOVO com os anexos anteriores somados aos do turno, ou o resultado do turno como veio
  # (nada anterior, mídia desligada, ou falha conhecida). Nunca muda o resultado recebido: o `EMPTY` é congelado.
  def self.completar(resultado, agent:, delivery:)
    new(resultado, agent: agent, delivery: delivery).completar
  end

  def initialize(resultado, agent:, delivery:)
    @resultado = resultado
    @agent = agent
    @delivery = delivery
  end

  def completar
    conversation = @delivery&.conversation
    return @resultado unless ler?(conversation)

    anexos = anteriores(conversation)
    return @resultado if anexos.empty?

    Autonomia::Agents::Operate::MessageMedia::Result.new(images: @resultado.images + fotos(conversation, anexos),
                                                         transcripts: @resultado.transcripts,
                                                         documents: @resultado.documents + no_teto(documentos(anexos)))
  rescue *FALHAS_DA_LEITURA => e
    Rails.logger.warn("[autonomia][contratados] anexos_anteriores_falharam agent=#{@agent&.id} #{e.class}")
    @resultado
  end

  private

  # Mídia ligada e turno aberto por uma mensagem do cliente: turno de evento ou de passagem (sem `origin_message_id`) não
  # tem "antes" a reler, e não varre os últimos anexos da conversa.
  def ler?(conversation)
    conversation.present? && @delivery.origin_message_id.present? && Autonomia::Agents::Config.operate_media_enabled?(@agent)
  end

  # Os anexos das mensagens públicas do cliente anteriores à que abriu o turno, do mais recente ao mais antigo, um por
  # CONTEÚDO (o checksum do upload): a mesma apólice mandada duas vezes é uma; dois "documento.pdf" diferentes são dois.
  def anteriores(conversation)
    do_cliente = conversation.messages.sem_importadas.chat.incoming.where(id: ...@delivery.origin_message_id)
                             .where("((messages.content_attributes #>> '{}')::jsonb ->> 'deleted_by_contact_at') IS NULL")
    do_cliente = ::Waha::ListaDeTransmissao.sem_as_da_equipe(do_cliente) # #4265
    ::Attachment.where(account_id: conversation.account_id, message_id: do_cliente.select(:id))
                .includes(:message, file_attachment: :blob)
                .order(message_id: :desc, id: :asc).limit(JANELA).to_a
                .uniq { |anexo| conteudo(anexo) }
  end

  # Os documentos que este turno ainda não leu (o extrator só lê documento; foto, áudio e vídeo da lista ficam de fora sozinhos).
  # O aviso do arquivo que o turno não abriu não conta como lido (#3991): a cópia anterior do mesmo conteúdo pode ter aberto
  # (o teto da mensagem, uma falha passageira), e o que não abre o extrator pula sem baixar.
  def documentos(anexos)
    ja_lidos = @resultado.documents.reject { |doc| doc[:aviso] }.filter_map { |doc| doc[:checksum] }
    ineditos = anexos.reject { |anexo| ja_lidos.include?(conteudo(anexo)) }
    return [] if ineditos.empty?

    extrator = Autonomia::Agents::Operate::MessageMedia.new(attachments: ineditos, agent: @agent)
    datados(extrator.documents(limit: MAX_DOCUMENTOS, attempts: TENTATIVAS), ineditos)
  end

  # Fotos anteriores só antes da cotação deste agente. Uma foto da rajada deste turno que veio antes da mensagem que o
  # abriu já está em `@resultado.images` (mesmo data-url, que é tudo o que o resultado guarda dela): não entra duas vezes
  # nem ocupa vaga. Uma extração POR ANEXO, preguiçosa, até achar MAX_FOTOS novas: o teto por chamada do extrator
  # (`Config::MAX_IMAGES_PER_MESSAGE`) nunca come as vagas, e no pior caso são baixadas as fotos do turno que estão na
  # janela (até `@resultado.images.size`) mais as MAX_FOTOS.
  def fotos(conversation, anexos)
    return [] if Autonomia::Agents::CotacaoDeAuto.exists?(conversation_id: conversation.id, autonomia_agent_id: @agent.id)

    anexos.select { |anexo| anexo.file_type.to_s == 'image' }.first(MAX_FOTOS + @resultado.images.size).lazy
          .flat_map { |anexo| Autonomia::Agents::Operate::MessageMedia.new(attachments: [anexo], agent: @agent).extract.images }
          .reject { |imagem| @resultado.images.include?(imagem) }
          .first(MAX_FOTOS)
  end

  # Os documentos na ordem dada até somar TETO_DE_CARACTERES: o que passa corta o último (com a marca de corte do turno,
  # `Config.truncate_text`) e os seguintes ficam de fora.
  def no_teto(docs)
    restante = TETO_DE_CARACTERES
    docs.each_with_object([]) do |doc, cabem|
      break cabem unless restante.positive?

      texto = Autonomia::Agents::Config.truncate_text(doc[:text], restante)
      restante -= texto.length
      cabem << doc.merge(text: texto)
    end
  end

  # Cada documento anterior com a data da mensagem em que o cliente o mandou. O extrator só lê anexo com blob, e o
  # checksum do documento é o do blob: todo documento acha a sua data.
  def datados(docs, anexos)
    enviados = anexos.to_h { |anexo| [conteudo(anexo), anexo.message.created_at] }
    docs.map { |doc| doc.merge(enviado_em: data(enviados.fetch(doc[:checksum]))) }
  end

  # dd/mm/aaaa no fuso da conta (o dos relatórios), ou no da aplicação quando a conta não tem um.
  def data(momento)
    zona = ActiveSupport::TimeZone[@delivery.conversation.account.reporting_timezone.to_s] || Time.zone
    momento.in_time_zone(zona).strftime('%d/%m/%Y')
  end

  # Sem blob não há conteúdo (e o extrator descarta o anexo de qualquer jeito): o próprio anexo.
  def conteudo(anexo)
    anexo.file&.blob&.checksum || "anexo:#{anexo.id}"
  end
end
