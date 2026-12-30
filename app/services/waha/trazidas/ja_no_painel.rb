# A mensagem do histórico que já está no painel sem o id do WhatsApp (#4259): a que chegou ao vivo ou saiu do painel. O conector
# guarda do lado dele o par "mensagem do WhatsApp, mensagem do painel". Quando esse par se perde, ele a entrega de novo, e só o
# conteúdo diz que é a mesma. Compara com a mensagem já gravada (`nova`), que passou pelos tratamentos da que chega ao vivo.
#
# É a mesma quando está com o mesmo contato, do mesmo lado, com o mesmo conteúdo, e:
# - entrou na hora em que foi mandada (`na_hora`, `parte_do_painel`, `pelo_tipo`);
# - ou entrou atrasada, com prova: o conector escreveu nela a hora original (`com_a_hora`), ou a repetiu três vezes seguidas, o
#   que faz quando não consegue guardar o par (`em_tres`).
#
# Na dúvida, não é a mesma: repetir incomoda, sumir perde a fala do cliente. Por isso a igual que chegou minutos depois, sozinha,
# não serve, e cada mensagem do painel responde por uma só do WhatsApp (o Gravar escreve nela o id). A exceção é a que saiu do
# painel com vários arquivos: no WhatsApp ela é uma mensagem para o texto e uma para cada arquivo.
class Waha::Trazidas::JaNoPainel
  FALHOU = Waha::RichNative::Inbound::MediaFailed

  # Quanto antes ou depois do envio a mesma mensagem é gravada no painel. Medido em 17,9 mil mensagens (12/2026): 98% cabem aqui,
  # e uma janela maior quase só acrescenta a repetição de verdade. A que sai do painel é gravada antes do envio.
  ANTES = 1.second
  ANTES_DO_PAINEL = 1.minute
  DEPOIS = 10.seconds
  # Sem os bytes para comparar, só a que está colada.
  COLADA = 5.seconds
  COLADA_DO_PAINEL = 20.seconds
  TRES_SEGUIDAS = 2.minutes
  # Passados 10 minutos, o conector põe a hora original no fim do texto: "`🗓️ Hoje, 16 de nov. • 09:07 BRT`". O fuso é o dele.
  # Sem texto, não tem onde pôr.
  ATRASO_SEM_HORA = 11.minutes
  ATRASO_SEM_TEXTO = 1.hour
  HORA_ORIGINAL = "\n`🗓️ ".freeze
  FUSO_DO_CONECTOR = 'America/Sao_Paulo'.freeze
  ATRASO_COM_HORA = 7.days
  # O que o conector põe antes do texto que não saiu do painel. No histórico ele não põe.
  AVISOS_DE_ORIGEM = [Waha::EcoDoCelular::PREFIXO, '*📱 Enviado via API*'].freeze
  # O texto escrito no painel vai ao WhatsApp com outra marcação, e volta diferente nestes sinais.
  MARCACAO = "*_~`\\\\[]() \n\r\t+-".freeze
  # O conector troca o formato destes antes de enviar o que saiu do painel, e os bytes mudam.
  CONVERTIDOS = %w[audio video].freeze
  TIPOS = { 'voice' => 'audio', 'sticker' => 'image', 'document' => 'file' }.freeze

  def initialize(nova, pacote)
    @nova = nova
    @pacote = pacote
  end

  def mensagem
    na_hora || parte_do_painel || pelo_tipo || em_tres || com_a_hora
  end

  private

  def na_hora
    return if faltou?

    perto.select { |candidata| mesmo_texto?(candidata) && mesmos_arquivos?(candidata) }
         .min_by { |candidata| (candidata.created_at - @pacote.data).abs }
  end

  # Um dos arquivos de uma mensagem do painel que tem vários.
  def parte_do_painel
    return if tipo.nil? || faltou?

    perto.find { |candidata| uma_das_partes?(candidata) && arquivos(candidata).include?(arquivos(@nova).first) }
  end

  # Não dá para comparar os bytes: o WhatsApp não tem mais o arquivo, ou ele foi convertido ao sair do painel. Vale a do mesmo
  # tipo e texto, se estiver colada.
  def pelo_tipo
    return if tipo.nil?

    a_unica(perto.select do |candidata|
      sem_bytes?(candidata) && colada?(candidata) && do_tipo?(candidata) && (mesmo_texto?(candidata) || uma_das_partes?(candidata))
    end)
  end

  def em_tres
    prazo = texto.blank? ? ATRASO_SEM_TEXTO : ATRASO_SEM_HORA
    iguais = atrasadas(prazo, limpo(texto)).select { |candidata| !do_painel?(candidata) && mesma_atrasada?(candidata) }
    seguidas = iguais.each_cons(3).find { |primeira, _, terceira| terceira.created_at - primeira.created_at <= TRES_SEGUIDAS }
    a_unica(seguidas.to_a)
  end

  def com_a_hora
    return if texto.blank?

    data = @pacote.data.in_time_zone(FUSO_DO_CONECTOR)
    a_unica(atrasadas(ATRASO_COM_HORA, HORA_ORIGINAL).select do |candidata|
      escrito, _, quando = candidata.content.rpartition(HORA_ORIGINAL)
      quando.include?(data.strftime(' %d de ')) && quando.include?(data.strftime(' %H:%M ')) && mesma_atrasada?(candidata, escrito)
    end)
  end

  def mesma_atrasada?(candidata, escrito = candidata.content)
    mesmo_texto?(candidata, escrito) && (faltou? ? do_tipo?(candidata) : mesmos_arquivos?(candidata))
  end

  # Sem comparar o arquivo com o dela, só serve se todas forem cópias de uma: duas fotos seguidas são duas mensagens.
  def a_unica(candidatas)
    candidatas.first if candidatas.uniq { |candidata| falhou?(candidata) ? candidata.id : arquivos(candidata) }.one?
  end

  def perto
    @perto ||= candidatas((@pacote.data - ANTES_DO_PAINEL)..(@pacote.data + DEPOIS)).select do |candidata|
      next em_partes?(candidata) || candidata.source_id.nil? if do_painel?(candidata)

      candidata.source_id.nil? && candidata.created_at >= @pacote.data - ANTES
    end
  end

  # O banco já separa as que têm o trecho: grupo movimentado tem centenas de mensagens por hora.
  def atrasadas(prazo, trecho)
    com_o_trecho = trecho.blank? ? { content: [nil, ''] } : ['position(? in messages.content) > 0', trecho]
    candidatas(@pacote.data..(@pacote.data + prazo)).where(source_id: nil).where(com_o_trecho)
  end

  # Em qualquer conversa do contato nesta caixa: a mensagem pode estar numa que já foi resolvida. A que falhou no painel nunca
  # chegou ao cliente.
  def candidatas(periodo)
    conversas = Conversation.where(account_id: @nova.account_id, inbox_id: @nova.inbox_id, contact_id: @nova.conversation.contact_id)
    Message.sem_importadas.where(account_id: @nova.account_id, conversation_id: conversas.select(:id), private: false, created_at: periodo,
                                 message_type: @pacote.nossa? ? %i[outgoing template] : :incoming)
           .where('messages.status IS DISTINCT FROM ?', Message.statuses[:failed])
           .includes(attachments: { file_attachment: :blob }).reorder(:created_at, :id)
  end

  def do_painel?(candidata)
    !candidata.incoming? && candidata.content_attributes.to_h['external_echo'].blank?
  end

  def em_partes?(candidata)
    do_painel?(candidata) && candidata.attachments.size > 1
  end

  # Cada arquivo dela vai sozinho, sem texto.
  def uma_das_partes?(candidata)
    texto.blank? && em_partes?(candidata)
  end

  def colada?(candidata)
    antes = do_painel?(candidata) ? COLADA_DO_PAINEL : ANTES
    candidata.created_at.between?(@pacote.data - antes, @pacote.data + COLADA)
  end

  # O texto da mensagem, sem o aviso que a `nova` leva no lugar do arquivo que faltou.
  def texto = faltou? ? @pacote.texto : @nova.content

  # A que foi editada depois vale também pelos textos anteriores: o histórico pode trazer o original.
  def mesmo_texto?(candidata, atual = candidata.content)
    procurado = falhou?(candidata) ? @nova.content : texto
    anteriores = Array(candidata.content_attributes.to_h[Waha::RichNative::Edits::HISTORY_KEY]).pluck('content')
    [atual, *anteriores].any? { |escrito| forma(escrito, candidata) == forma(procurado, candidata) }
  end

  def forma(escrito, candidata)
    do_painel?(candidata) ? escrito.to_s.delete(MARCACAO) : limpo(escrito)
  end

  def limpo(escrito)
    AVISOS_DE_ORIGEM.reduce(escrito.to_s.strip) { |resto, aviso| resto.delete_prefix(aviso) }.strip
  end

  def mesmos_arquivos?(candidata)
    return @nova.attachments.empty? if em_partes?(candidata)

    !falhou?(candidata) && arquivos(candidata) == arquivos(@nova)
  end

  # O tipo e os bytes de cada um. Contato e localização não têm arquivo.
  def arquivos(mensagem)
    mensagem.attachments.map do |anexo|
      [anexo.file_type, anexo.file.blob&.checksum || [anexo.fallback_title.to_s, anexo.coordinates_lat, anexo.coordinates_long]]
    end
  end

  def sem_bytes?(candidata)
    faltou? || (do_painel?(candidata) && CONVERTIDOS.include?(tipo))
  end

  # A que chegou ao vivo também pode ter ficado sem o arquivo: aí o tipo está no aviso.
  def do_tipo?(candidata)
    return tipo_de(candidata.content_attributes[FALHOU::KEY]) == tipo if falhou?(candidata)

    candidata.attachments.any? { |anexo| anexo.file_type == tipo }
  end

  def falhou?(candidata)
    candidata.content_attributes.to_h[FALHOU::KEY].is_a?(Hash)
  end

  def faltou? = @pacote.arquivo_que_faltou.present?
  def tipo = faltou? ? tipo_de(@pacote.arquivo_que_faltou) : @nova.attachments.first&.file_type
  def tipo_de(aviso) = TIPOS.fetch(aviso['kind'], aviso['kind'])
end
