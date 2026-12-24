# O link de "Meus seguros" (#4145). O endereço é `/meus-seguros/<publico>#<segredo>`: `publico` acha a linha e a marca da
# corretora; o segredo fica depois do "#", que o navegador não manda ao servidor, e a página o entrega no corpo do pedido.
# Aqui só existe o resumo dele, e por isso cada envio cria um link: não há como ler o antigo para mandar de novo.
#
# O link que abre num aparelho já reconhecido ganha outra VALIDADE inteira: quem usa a página não cai em link vencido.
class Carteira::LinkDosSeguros < ApplicationRecord
  self.table_name = 'carteira_links_dos_seguros'

  VALIDADE = 1.year
  CAMINHO = '/meus-seguros'.freeze
  TAMANHO_DO_PUBLICO = 12
  BYTES_DO_SEGREDO = 16

  belongs_to :account
  belongs_to :contact
  belongs_to :inbox, optional: true
  belongs_to :user, optional: true

  scope :nao_cancelados, -> { where(cancelado_em: nil) }
  scope :que_valem, -> { nao_cancelados.where(expira_em: Time.current..) }

  # Só no link recém-criado.
  attr_reader :segredo

  def self.criar!(contato, inbox: nil, user: nil)
    new(account_id: contato.account_id, contact: contato, inbox: inbox, user: user, expira_em: VALIDADE.from_now).tap(&:sortear!)
  end

  # Com o segredo errado, a resposta é a de um link que não existe.
  def self.com(publico, segredo)
    link = find_by(publico: publico.to_s)
    link if link && ActiveSupport::SecurityUtils.secure_compare(link.segredo_digest, digest(segredo))
  end

  def self.digest(texto) = Digest::SHA256.hexdigest(texto.to_s)

  def sortear!
    @segredo = SecureRandom.urlsafe_base64(BYTES_DO_SEGREDO)
    update!(publico: SecureRandom.alphanumeric(TAMANHO_DO_PUBLICO), segredo_digest: self.class.digest(@segredo))
  end

  def endereco
    "#{ENV.fetch('FRONTEND_URL', '').to_s.chomp('/')}#{CAMINHO}/#{publico}##{segredo}"
  end

  def cancelado? = cancelado_em.present?

  def vencido? = expira_em <= Time.current

  def vale? = !cancelado? && !vencido?

  def abriu!
    update!(aberto_em: Time.current, expira_em: VALIDADE.from_now)
  end
end
