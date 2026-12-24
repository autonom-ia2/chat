module Autonomia
  module Agents
    module Operate
      # Track B (Onda 2): extrai a mídia das mensagens INCOMING do turno atual (as que o cliente acabou
      # de mandar) e a converte no que o Answerer consome:
      #   - imagem/figurinha (file_type:image) -> data-url base64 inline (input_image). Lê o blob via
      #     ActiveStorage (`blob.download`), NUNCA URL pública/assinada -> anti-SSRF e sem vazar signed URL.
      #     Allowlist de content-type (IMAGE_CONTENT_TYPES) + <= MAX_IMAGE_BYTES + teto MAX_IMAGES_PER_MESSAGE.
      #   - áudio (file_type:audio) -> transcrição via Crm::Ai::TranscriptionClient (cred OpenAI da conta,
      #     NÃO loga o conteúdo), cacheada em attachment.meta['transcribed_text'] (chave compartilhada com a EE).
      #   - arquivo (file_type:file) -> texto, pelo leitor da base de conhecimento do formato (#3991: PDF, Word, Excel,
      #     PowerPoint, CSV, texto, JSON e Markdown; a Lia, só PDF, como antes). Ver `FormatosDaConversa`.
      #   - vídeo (file_type:video, #3991) -> a fala, pelo mesmo transcritor do áudio, como documento (não como áudio: a
      #     resposta por voz é só para quem mandou áudio). A imagem do vídeo não é lida (`FormatosDaConversa`).
      #
      # NENHUM ARQUIVO SOME (#3991): o que chegou e não foi lido (formato que não abre, grande demais, escaneado, com senha,
      # além do teto da mensagem, vídeo sem fala; e a foto que o modelo não vê, #3998) entra nos documentos como AVISO
      # (`aviso: true`), com o caminho que o agente oferece ao cliente em uma frase. Fora da Lia: lá, o que não é lido
      # continua de fora, como antes.
      #
      # Fail-safe: erro em um anexo é engolido (o turno segue com o que deu certo). NUNCA loga base64 nem
      # o texto transcrito. Stickers do WhatsApp chegam como file_type:image (webp) -> cobertos pelo path de imagem.
      class MessageMedia
        Result = Struct.new(:images, :transcripts, :documents, keyword_init: true) do
          def empty?
            images.empty? && transcripts.empty? && documents.empty?
          end
        end

        EMPTY = Result.new(images: [], transcripts: [], documents: []).freeze

        # O `Knowledge::Processors::Pdf` espera uma FONTE da base de conhecimento (`file`,
        # `reference`, `source_type`). Um anexo de conversa tem o blob mas não o resto. Este
        # adaptador dá ao processor a forma que ele pede, sem tocar no caminho de ingestão — que é
        # o mesmo código, exercitado todo dia pelo outro consumidor.
        SourceLike = Struct.new(:file, :reference, :source_type)

        # O anexo está "em leitura" pelo leitor de mídia do CRM: transcrever aqui seria pagar duas vezes (#2109).
        EM_LEITURA = :em_leitura

        # Os formatos, os avisos e a regra da Lia (#3991).
        Formatos = ::Autonomia::Agents::Operate::FormatosDaConversa

        # Depois do `extract` (#4011): os ids dos anexos cuja imagem chegou ao modelo, na ordem das imagens (nil sem nenhuma), os dos
        # vídeos cuja fala chegou a ele (nil sem nenhum), e os das menções em story que já saíram do ar.
        attr_reader :vistas, :ouvidos

        def fora_do_ar = @fora_do_ar ||= []

        # `messages:` é o caminho do turno (os anexos das mensagens); `attachments:` é o do especialista,
        # que já escolheu os anexos (entrega 1). Um ou outro.
        def initialize(agent:, messages: [], attachments: nil)
          @messages = Array(messages)
          @attachments = attachments
          @agent = agent
        end

        # -> Result (images: [data-url], transcripts: [String], documents: [{name:, text:, checksum:}])
        # `videos: false`: sem transcrever a fala do vídeo (a ligação ao vivo, que não espera o transcritor).
        def extract(videos: true)
          return EMPTY if attachments.empty?

          # #4011: a menção num story tem só o link. Aberta, vale como a foto ou o vídeo que ela é. A Lia não lê vídeo.
          ::Autonomia::Agents::Operate::StoryPeloLink.abrir(attachments, videos: videos && !lia?, fora_do_ar: fora_do_ar) do |abertos|
            images, avisos_das_fotos = collect_images(abertos)
            Result.new(images: images, transcripts: collect_transcripts(abertos),
                       documents: collect_documents(abertos) + avisos_das_fotos + (videos ? collect_videos(abertos) : []))
          end
        rescue StandardError => e
          Rails.logger.warn("[autonomia][operate] media_extract_failed agent=#{@agent.id} #{e.class}")
          EMPTY
        end

        # SÓ OS DOCUMENTOS (entrega 1): até `limit` documentos LEGÍVEIS, na ordem dada, em até `attempts`
        # EXTRAÇÕES — um PDF sem camada de texto não ocupa vaga, porque quem procura é o especialista e a
        # vaga é para uma apólice que se leia; mas cada tentativa baixa e lê um PDF, e é o orçamento de
        # tentativas que limita a espera. Sem pagar transcrição de áudio nem baixar imagem: nada disso
        # serve ao formulário. (O turno do principal continua em `extract`, com o teto por mensagem
        # contado ANTES de extrair — `attempts` igual a `limit` é exatamente isso.)
        # Os PDFs primeiro (#3991): três planilhas recentes não escondem a apólice.
        def documents(limit: Config::MAX_DOCUMENTS_PER_MESSAGE, attempts: limit)
          elegiveis = attachments.select { |attachment| document?(attachment) }
                                 .partition { |attachment| formato(attachment.file.blob) == 'pdf' }.flatten(1).first(attempts)
          elegiveis.lazy.map { |attachment| ler_documento(attachment) }.reject { |doc| doc.nil? || doc[:aviso] }.first(limit)
        rescue StandardError => e
          Rails.logger.warn("[autonomia][operate] media_extract_failed agent=#{@agent&.id} #{e.class}")
          []
        end

        private

        # A mensagem que o cliente apagou guarda o anexo, e ele não é lido (#3991). Os tetos leem os primeiros: dentro da mensagem vale
        # a ordem em que o cliente mandou, porque o banco não garante nenhuma (#4213). O anexo ainda sem id fica no fim.
        def attachments
          @attachments ||= @messages.reject { |message| message.content_attributes.to_h['deleted_by_contact_at'] }
                                    .flat_map { |message| message.attachments.sort_by.with_index { |anexo, i| [anexo.id || Float::INFINITY, i] } }
        end

        # -> [data-urls, avisos]. Capa ANTES de baixar: limita blob.download a MAX_IMAGES_PER_MESSAGE. A foto que não chega ao
        # modelo (além do teto, grande demais, num formato que ele não vê, que não baixou) vira aviso, como o documento (#3998);
        # na Lia, como antes, fica de fora calada.
        def collect_images(attachments)
          fotos = attachments.select { |attachment| attachment.file_type.to_s == 'image' || foto_em_arquivo?(attachment) }
          vistas = fotos.first(Config::MAX_IMAGES_PER_MESSAGE).map { |attachment| [attachment, image_data_url(attachment)] }
          avisos = vistas.reject(&:last).map { |attachment, _| aviso_da_foto(attachment) } +
                   fotos.drop(Config::MAX_IMAGES_PER_MESSAGE).map { |attachment| aviso_da_foto(attachment, :foto_alem_do_teto) }
          [imagens_das(vistas), avisos.compact]
        end

        def imagens_das(vistas)
          @vistas, imagens = vistas.select(&:last).map { |attachment, imagem| [attachment.id, imagem] }.transpose
          imagens.to_a
        end

        # Sem `motivo`, o da foto que não chegou ao modelo. A foto sem arquivo (só o link do canal) não tem nome para o aviso:
        # fica de fora, como antes.
        def aviso_da_foto(attachment, motivo = nil)
          blob = attachment.file&.blob
          return if blob.blank?

          aviso(attachment, motivo || motivo_da_foto(blob))
        end

        # O formato primeiro: a foto num formato que o modelo não vê não abre menor.
        def motivo_da_foto(blob)
          return :foto_formato unless Config::IMAGE_CONTENT_TYPES.include?(Formatos.tipo(blob))

          blob.byte_size > Config::MAX_IMAGE_BYTES ? :foto_grande : :foto_nao_vista
        end

        # Blob -> data-url base64. Checa byte_size ANTES de baixar (evita carregar um anexo gigante na
        # memória) e DEPOIS (defesa em profundidade). content-type validado contra a allowlist do builder.
        def image_data_url(attachment)
          blob = attachment.file&.blob
          return if blob.blank?

          content_type = blob.content_type.to_s.downcase.split(';').first
          return unless Config::IMAGE_CONTENT_TYPES.include?(content_type)
          return if blob.byte_size > Config::MAX_IMAGE_BYTES

          data = blob.download
          return if data.blank? || data.bytesize > Config::MAX_IMAGE_BYTES

          "data:#{content_type};base64,#{Base64.strict_encode64(data)}"
        rescue StandardError => e
          # Anexo ilegível ou storage fora: a foto vira aviso (#3998), e o turno segue. NUNCA loga o conteúdo.
          Rails.logger.warn("[autonomia][operate] image_read_failed attachment=#{attachment.id} #{e.class}")
          nil
        end

        # Arquivo anexado -> texto. Na renovação é a apólice, e é ela que traz classe de bônus, sinistros, seguradora
        # anterior e as coberturas contratadas — o que faz a cotação sair sem interrogatório. Capa ANTES de baixar, como nas
        # imagens: só os primeiros MAX_DOCUMENTS_PER_MESSAGE que se podem ler são baixados; o resto vira aviso (#3991).
        def collect_documents(attachments)
          vagas = Config::MAX_DOCUMENTS_PER_MESSAGE
          attachments.select { |attachment| arquivo?(attachment) && !foto_em_arquivo?(attachment) }.filter_map do |attachment|
            motivo = sem_leitura(attachment) || (:alem_do_teto unless vagas.positive?)
            next aviso(attachment, motivo) if motivo

            vagas -= 1
            ler_documento(attachment)
          end
        end

        # `file_type` do Chatwoot para PDF, Word e planilha é `:file` — genérico. Quem decide é o formato do blob.
        def arquivo?(attachment)
          attachment.file_type.to_s == 'file' && attachment.file&.blob.present? && !Formatos.ignorado?(attachment.file.blob)
        end

        # A foto que o WhatsApp manda "como documento" chega como arquivo: vai para o leitor de foto (#3991). A Lia, como antes.
        def foto_em_arquivo?(attachment)
          arquivo?(attachment) && Formatos.foto?(attachment.file.blob, @agent)
        end

        def document?(attachment)
          arquivo?(attachment) && sem_leitura(attachment).nil?
        end

        # Por que o arquivo nem é baixado: o formato não abre aqui ou ele passa do teto. nil quando é para ler.
        def sem_leitura(attachment)
          blob = attachment.file.blob
          return :formato if formato(blob).nil?

          :grande if blob.byte_size > Config::MAX_DOCUMENT_BYTES
        end

        # O formato do leitor da base ('pdf', 'docx', ...), ou nil.
        def formato(blob)
          Formatos.formato(blob, @agent)
        end

        def lia?
          Formatos.lia?(@agent)
        end

        # O aviso no lugar do arquivo que não foi lido; nil na Lia.
        def aviso(attachment, motivo)
          leitor.aviso(attachment, motivo)
        end

        # -> { name:, text:, checksum: }, o aviso, ou nil (na Lia). `ArquivoDaConversa`.
        def ler_documento(attachment)
          leitor.ler(attachment)
        end

        def leitor
          @leitor ||= ::Autonomia::Agents::Operate::ArquivoDaConversa.new(@agent)
        end

        # A fala do vídeo, pelo transcritor do áudio (o mesmo cache e a mesma reserva), como documento. Vídeo além do teto: o aviso
        # do teto. Grande demais, num formato que o transcritor não abre, ou sem chave de IA na conta: o vídeo não é ouvido, e o
        # aviso diz isso, não que ele não tem fala. A Lia não lê vídeo.
        def collect_videos(attachments)
          return [] if lia?

          videos = attachments.select { |attachment| attachment.file_type.to_s == 'video' && attachment.file&.blob.present? }
          videos.each_with_index.map do |attachment, indice|
            indice >= Formatos::MAX_VIDEOS ? aviso(attachment, :video_alem_do_teto) : do_video(attachment)
          end
        end

        def do_video(attachment)
          return aviso(attachment, :video_nao_ouvido) unless se_ouve?(attachment)

          fala = transcript_for(attachment, credencial, ate_em)
          return aviso(attachment, :video_sem_fala) if fala.blank?

          (@ouvidos ||= []) << attachment.id
          blob = attachment.file.blob
          { name: blob.filename.to_s, checksum: blob.checksum,
            text: format(Formatos::FALA_DO_VIDEO, texto: Config.truncate_text(fala, Config::MAX_DOCUMENT_CHARS)) }
        end

        def se_ouve?(attachment)
          Formatos.video_que_se_ouve?(attachment.file.blob) && credencial.present?
        end

        # Uma credencial e um só prazo no turno para esperar o leitor do CRM, em todos os áudios e vídeos: no máximo
        # ESPERA_EM_LINHA.
        def credencial
          return @credencial if defined?(@credencial)

          @credencial = Crm::Ai::CredentialResolver.new(account: @agent.account).resolve
        end

        def ate_em
          @ate_em ||= Crm::Ai::ReservaDaMidia::ESPERA_EM_LINHA.from_now
        end

        def collect_transcripts(attachments)
          # Capa ANTES de transcrever: limita a custo/latência da API a no máximo MAX_AUDIO_PER_MESSAGE.
          audios = attachments.select { |attachment| attachment.file_type.to_s == 'audio' }
                              .first(Config::MAX_AUDIO_PER_MESSAGE)
          return [] if audios.empty? || credencial.blank?

          audios.filter_map { |attachment| transcript_for(attachment, credencial, ate_em) }
        end

        # Transcreve (ou reusa o cache compartilhado). NUNCA loga o texto. Falha de transcrição -> nil (o
        # prompt v2 manda pedir o texto/resumo quando não há transcrição).
        def transcript_for(attachment, credential, ate_em)
          cached = attachment.meta.to_h['transcribed_text'].to_s
          return cached if cached.present?

          lido_pelo_crm = texto_do_leitor_do_crm(attachment, ate_em)
          return lido_pelo_crm if lido_pelo_crm.present?

          texto = transcrever_uma_vez(attachment, credential)
          texto == EM_LEITURA ? texto_do_leitor_do_crm(attachment, ate_em) : texto.presence
        rescue StandardError => e
          Rails.logger.warn("[autonomia][operate] transcription_failed attachment=#{attachment.id} #{e.class}")
          nil
        end

        # A mesma reserva do leitor de mídia do CRM (Crm::Ai::ReservaDaMidia, #2141): trava curta que relê o cache e marca
        # o anexo "em leitura"; a transcrição roda fora de transação. Quem chega depois (o leitor do CRM ou outro turno)
        # vê a marca e espera o texto em vez de pagar de novo. Sem reserva: o texto já gravado, ou EM_LEITURA quando outro
        # processo está pagando (o turno espera o texto dele fora da trava).
        def transcrever_uma_vez(attachment, credential)
          dono = Crm::Ai::ReservaDaMidia.reservar(attachment) { attachment.meta.to_h['transcribed_text'].blank? }
          return attachment.meta.to_h['transcribed_text'].to_s.presence || EM_LEITURA unless dono

          text = nil
          begin
            text = Crm::Ai::TranscriptionClient.new(credential: credential).transcribe(attachment).to_s.strip
          ensure
            cache_transcript(attachment, text, dono) # best-effort: alimenta ESTE turno mesmo se o cache falhar
          end
          text
        end

        # O leitor de mídia do CRM lê fora da trava (#2109) e marca o anexo "em leitura" (Crm::Ai::ReservaDaMidia): o turno
        # espera o texto dele até `ate_em` antes de pagar a transcrição de novo. -> o texto, ou nil (a marca seguiu válida:
        # o turno vai sem a transcrição, e o leitor grava o texto para o próximo).
        def texto_do_leitor_do_crm(attachment, ate_em)
          return unless Crm::Ai::ReservaDaMidia.lendo?(attachment.meta.to_h)

          Crm::Ai::ReservaDaMidia.esperar(attachment, ate_em: ate_em).meta.to_h['transcribed_text'].to_s.presence
        end

        # Cache compartilhado (attachment.meta['transcribed_text']), gravado sobre o meta atual, e a reserva liberada (com
        # ou sem texto). NUNCA derruba o turno se a escrita falhar: a marca vence no PRAZO.
        def cache_transcript(attachment, text, dono)
          Crm::Ai::ReservaDaMidia.gravar(attachment, dono: dono) { |meta| text.present? ? meta.merge('transcribed_text' => text) : meta }
        rescue StandardError => e
          Rails.logger.warn("[autonomia][operate] transcription_cache_failed attachment=#{attachment.id} #{e.class}")
          nil
        end
      end
    end
  end
end
