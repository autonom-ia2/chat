# A mensagem do histórico que já está no painel sem o id do WhatsApp (#4259): a que chegou ao vivo ou saiu do painel. O conector
# guarda do lado dele o par "mensagem do WhatsApp, mensagem do painel". Quando esse par se perde, ele a entrega de novo, e só o
# conteúdo diz que é a mesma. Compara com a mensagem já gravada (`nova`), que passou pelos tratamentos da que chega ao vivo.
#
# É a mesma quando está com o mesmo contato, do mesmo lado, com o mesmo conteúdo, e:
# - entrou na hora em que foi mandada (`na_hora`, `parte_do_painel`, `sem_o_arquivo`);
# - ou entrou atrasada, com prova: o conector escreveu nela a hora original (`com_a_hora`), ou a repetiu três vezes seguidas, o
#   que faz quando não consegue guardar o par (`em_tres`).
#
# Na dúvida, não é a mesma: repetir incomoda, sumir perde a fala do cliente. Por isso a igual que chegou minutos depois, sozinha,
# não serve, e cada mensagem do painel responde por uma só do WhatsApp (o Gravar escreve nela o id). A exceção é a que saiu do
# painel com vários arquivos: no WhatsApp ela é uma mensagem para o texto e uma para cada arquivo.
class Waha::Trazidas::JaNoPainel
  # Ao vivo, 97% entram em até 5 segundos (medido em 17,9 mil mensagens, 12/2026). A que sai do painel é gravada antes do envio.
  ANTES = 10.seconds
  ANTES_DO_PAINEL = 1.minute
  DEPOIS = 30.seconds
  # Sem o arquivo para comparar, só a que está colada: duas fotos seguidas são duas mensagens.
  COLADA = 5.seconds
  ATRASO = 1.hour
  TRES_SEGUIDAS = 2.minutes
  # Passados 10 minutos, o conector põe a hora original no fim do texto: "`🗓️ Hoje, 16 de nov. • 09:07 BRT`".
  HORA_ORIGINAL = "\n`🗓️ ".freeze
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
    na_hora || parte_do_painel || sem_o_arquivo || em_tres || com_a_hora
  end

  private

  def na_hora
    perto.select { |candidata| igual?(candidata) }.min_by { |candidata| (candidata.created_at - @pacote.data).abs }
  end

  # Um dos arquivos de uma mensagem do painel que tem vários.
  def parte_do_painel
    arquivo = @nova.attachments.first
    return if arquivo.nil? || @nova.content.present?

    perto.find { |candidata| em_partes?(candidata) && candidata.attachments.any? { |anexo| mesmo_arquivo?(anexo, arquivo, do_painel: true) } }
  end

  # O WhatsApp não tem mais o arquivo, e não há legenda. Vale a do mesmo tipo, se for a única.
  def sem_o_arquivo
    return if !faltou? || @pacote.texto

    coladas = perto.select { |candidata| candidata.created_at <= @pacote.data + COLADA && so_o_arquivo?(candidata) }
    coladas.first if coladas.one?
  end

  def so_o_arquivo?(candidata)
    kind = @pacote.arquivo_que_faltou['kind']
    (candidata.content.blank? || em_partes?(candidata)) &&
      candidata.attachments.any? { |anexo| anexo.file_type == TIPOS.fetch(kind, kind) }
  end

  def em_tres
    iguais = candidatas(@pacote.data..(@pacote.data + ATRASO)).select { |candidata| !do_painel?(candidata) && igual?(candidata) }
    iguais.each_cons(3).find { |primeira, _, terceira| terceira.created_at - primeira.created_at <= TRES_SEGUIDAS }&.first
  end

  def com_a_hora
    return if @nova.content.blank?

    periodo = @pacote.data..(@pacote.data + ATRASO_COM_HORA)
    candidatas(periodo, ['position(? in messages.content) > 0', HORA_ORIGINAL]).find do |candidata|
      texto, _, hora = candidata.content.rpartition(HORA_ORIGINAL)
      # Só os minutos: a hora sai no fuso e no idioma do conector.
      hora.include?(@pacote.data.strftime(':%M ')) && limpo(texto) == limpo(@nova.content) && mesmos_arquivos?(candidata)
    end
  end

  def perto
    @perto ||= candidatas((@pacote.data - ANTES_DO_PAINEL)..(@pacote.data + DEPOIS)).select do |candidata|
      do_painel?(candidata) || candidata.created_at >= @pacote.data - ANTES
    end
  end

  # Em qualquer conversa do contato nesta caixa: a mensagem pode estar numa que já foi resolvida.
  def candidatas(periodo, filtro = nil)
    conversas = Conversation.where(account_id: @nova.account_id, inbox_id: @nova.inbox_id, contact_id: @nova.conversation.contact_id)
    lado = @pacote.nossa? ? %i[outgoing template] : :incoming
    Message.sem_importadas
           .where(account_id: @nova.account_id, conversation_id: conversas.select(:id), message_type: lado, private: false, created_at: periodo)
           .where(filtro).includes(attachments: { file_attachment: :blob }).reorder(:created_at, :id)
           .select { |candidata| candidata.source_id.nil? || em_partes?(candidata) }
  end

  def do_painel?(candidata)
    !candidata.incoming? && candidata.content_attributes.to_h['external_echo'].blank?
  end

  def em_partes?(candidata)
    do_painel?(candidata) && candidata.attachments.size > 1
  end

  def igual?(candidata)
    mesmo_texto?(candidata) && mesmos_arquivos?(candidata)
  end

  def mesmo_texto?(candidata)
    return limpo(candidata.content) == limpo(@nova.content) unless do_painel?(candidata)

    candidata.content.to_s.delete(MARCACAO) == @nova.content.to_s.delete(MARCACAO)
  end

  def limpo(texto)
    AVISOS_DE_ORIGEM.reduce(texto.to_s.strip) { |resto, aviso| resto.delete_prefix(aviso) }.strip
  end

  # Sem o arquivo, a legenda decide.
  def mesmos_arquivos?(candidata)
    return true if faltou? && @pacote.texto
    return @nova.attachments.empty? if em_partes?(candidata)
    return false if candidata.attachments.size != @nova.attachments.size

    candidata.attachments.zip(@nova.attachments).all? { |anexo, novo| mesmo_arquivo?(anexo, novo, do_painel: do_painel?(candidata)) }
  end

  def mesmo_arquivo?(anexo, novo, do_painel:)
    return false if anexo.file_type != novo.file_type

    (do_painel && CONVERTIDOS.include?(anexo.file_type)) || conteudo(anexo) == conteudo(novo)
  end

  # Contato e localização não têm arquivo.
  def conteudo(anexo)
    anexo.file.blob&.checksum || [anexo.fallback_title.to_s, anexo.coordinates_lat, anexo.coordinates_long]
  end

  def faltou? = @pacote.arquivo_que_faltou.present?
end
