# O CPF dos documentos que o cliente fotografou (CNH, RG, CPF), procurado quando ele não está escrito (Carteira::ClienteDoNumero). Só as
# fotos mais novas: cada uma é lida uma vez só, e o cliente espera.
#
# Não depende da flag que lê toda mídia na chegada: quem autoriza é a chave do agente. O leitor confere a credencial e o teto do dia.
class Carteira::CpfNasFotos
  FOTOS_LIDAS = 3
  PRAZO = 10.seconds

  def initialize(account, mensagens)
    @account = account
    @mensagens = mensagens
  end

  # -> os CPFs lidos. O que não deu para ler não traz nada.
  def call
    documentos.flat_map { |lido| Array(lido['campos']) }.filter_map { |campo| campo['valor'] if campo['nome'] == 'cpf' }
  end

  private

  def documentos
    return [] unless Crm::Ai::Config.media_enabled?

    leitor = Crm::Ai::LeitorDeDocumento.new(account: @account)
    ate_em = PRAZO.from_now
    fotos.filter_map do |foto|
      resta = (ate_em - Time.current).floor
      leitor.ler(foto, prazo: [resta, Crm::Ai::LeitorDeDocumento::PRAZO].min) if resta.positive?
    end
  end

  def fotos
    @mensagens.flat_map(&:attachments).select { |anexo| %w[image file].include?(anexo.file_type.to_s) }.first(FOTOS_LIDAS)
  end
end
