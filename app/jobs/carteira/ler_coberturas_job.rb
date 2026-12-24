# A leitura das coberturas do PDF de um seguro (#4030; Carteira::Coberturas::Ler) e, depois dela, o texto inteiro dele, que não custa
# (#4184; Carteira::TextoDoPdf). Recebe só os ids do seguro e do arquivo: nada do PDF nem do segurado entra na fila. Quem põe
# na fila é Carteira::Coberturas.pedir.
class Carteira::LerCoberturasJob < ApplicationJob
  # Fila com threads só dela: são até 12 páginas de OCR e a IA, e uma carteira grande não pode ocupar as threads que respondem
  # aos clientes de todas as contas.
  queue_as AgentToolsQueue::LEITURAS.to_sym
  # A IA ou o OCR fora do ar, ou o arquivo ainda subindo: tenta mais uma vez e desiste sem barulho; a rotina pede de novo no
  # dia seguinte (Carteira::Coberturas::PERDIDA).
  retry_on(Carteira::Leitor::Campos::Falhou, ActiveStorage::FileNotFoundError, wait: 5.minutes, attempts: 2) do |job, erro|
    Rails.logger.warn("[carteira][coberturas] apolice=#{job.arguments.first} desistiu #{erro.class}")
    job.desistir
  end
  # Com o cliente esperando, a nova tentativa vem logo (`retry_job`).
  ESPERA_DO_CLIENTE = 30.seconds

  # A conta foi desligada, ou ficou sem a IA, entre o pedido e a leitura.
  discard_on Carteira::Leitor::Campos::Desligada, Carteira::Leitor::Campos::SemIa

  # Uma leitura por vez de cada PDF: a da rotina e a do cliente que perguntou não são pagas as duas. A trava dura mais que a
  # leitura mais longa (o OCR de até 100 páginas e a IA) e solta sozinha se o processo cair. Quem a encontra ocupada volta depois: se o
  # PDF já foi lido, não há o que fazer.
  TRAVA = 30.minutes
  Ocupada = Class.new(StandardError)
  retry_on(Ocupada, wait: 1.minute, attempts: 35) { |job, _| Rails.logger.warn("[carteira][coberturas] apolice=#{job.arguments.first} ocupada") }

  # pedida_em: o instante do pedido, em segundos (`desistir`).
  def perform(apolice_id, arquivo_id, _pedida_em = nil)
    apolice = Carteira::Apolice.find_by(id: apolice_id)
    return if apolice.nil?

    leu = Redis::LockManager.new.with_lock("carteira:coberturas:lendo:#{apolice_id}:#{arquivo_id}", TRAVA.to_i) do
      Carteira::Coberturas::Ler.new(apolice, arquivo_id).call
      Carteira::TextoDoPdf.tirar(apolice) if tirar_o_texto?(apolice, arquivo_id)
    end
    raise Ocupada unless leu
  end

  def retry_job(options = {})
    logo = queue_name == AgentToolsQueue::LEITURAS_AGORA && !options[:error].is_a?(Ocupada)
    super(logo ? options.merge(wait: ESPERA_DO_CLIENTE) : options)
  end

  # Público: o bloco do `retry_on` chama. Só a leitura de quem está esperando, e só do pedido que ainda vale: a da rotina, ou a de um
  # pedido anterior, não encerra a espera do cliente.
  def desistir
    return unless queue_name == AgentToolsQueue::LEITURAS_AGORA

    apolice_id, arquivo_id, pedida_em = arguments
    apolice = Carteira::Apolice.find_by(id: apolice_id, coberturas_do_pdf: arquivo_id)
    Carteira::Coberturas.desistiu!(apolice) if apolice && apolice.coberturas_pedidas_em.to_i == pedida_em
  end

  private

  def tirar_o_texto?(apolice, arquivo_id)
    apolice.coberturas_do_pdf == arquivo_id && Carteira::Coberturas.falta_o_texto?(apolice) && Carteira::Coberturas.liberada?(apolice.account)
  end
end
