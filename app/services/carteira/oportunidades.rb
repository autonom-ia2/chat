# O que cada cliente ainda não tem com a corretora (#4144): poucas oportunidades que fazem sentido, cada uma um grupo pronto
# da lista de pessoas (Carteira::NaListaDePessoas), de onde saem a campanha e os cards. Não é uma matriz com todos os tipos.
#
# "Tem com você" (TEM_COM_VOCE) é o seguro da corretora que ainda vale. O vencido e o cancelado não contam. O renovado sem a
# apólice nova guardada conta por até um ano depois do fim: a pessoa renovou, só falta o registro, e oferecer de novo o que
# ela acabou de renovar seria erro da corretora. "Não tem" (TEM) olha também o seguro de outra corretora (`de_fora`): quem
# tem fora não entra no grupo, porque o lembrete da renovação já cuida dela.
#
# O seguro da empresa não é da pessoa que responde por ela: o auto da frota não vira "tem auto, não tem residencial". Por
# isso as três primeiras só olham o que está no nome da pessoa, e as duas de empresa conferem também os seguros que a mesma
# empresa tem com outra pessoa de contato. Na dúvida (qualquer seguro daquele tipo com a mesma pessoa), ela fica de fora.
#
# A tela diz o mesmo na ficha, com a mesma regra (relacionamentos/carteira/oportunidades.js, `aindaTem`).
class Carteira::Oportunidades
  RENOVADO_VALE_POR = 1.year
  TEM = <<~SQL.squish.freeze
    carteira_apolices.account_id = :conta_da_carteira AND carteira_apolices.cancelado_em IS NULL
    AND (carteira_apolices.fim_vigencia >= :hoje
         OR (carteira_apolices.renovado_em IS NOT NULL AND carteira_apolices.fim_vigencia >= :ha_um_ano
             AND NOT EXISTS (SELECT 1 FROM carteira_apolices nova WHERE nova.apolice_anterior_id = carteira_apolices.id)))
  SQL

  def self.da_pessoa(tipo)
    "BOOL_OR(carteira_apolices.tipo = '#{tipo}' AND NOT carteira_apolices.de_fora AND carteira_apolices.company_id IS NULL)"
  end

  def self.nao_tem(tipo)
    "NOT BOOL_OR(carteira_apolices.tipo = '#{tipo}')"
  end

  # Um seguro da corretora deste tipo, de uma empresa que não tem o outro (nem com outra pessoa de contato).
  def self.da_empresa_sem(tipo, falta)
    <<~SQL.squish
      BOOL_OR(carteira_apolices.tipo = '#{tipo}' AND NOT carteira_apolices.de_fora AND carteira_apolices.company_id IS NOT NULL
              AND carteira_apolices.company_id NOT IN (SELECT carteira_apolices.company_id FROM carteira_apolices
                WHERE #{TEM} AND carteira_apolices.tipo = '#{falta}' AND carteira_apolices.company_id IS NOT NULL))
    SQL
  end

  # Na ordem da tela. O id é o do grupo na lista de pessoas; a condição vale sobre os seguros que a pessoa tem (TEM).
  CONDICOES = {
    'auto_sem_residencial' => [da_pessoa('auto'), nao_tem('residencial')],
    'residencial_sem_auto' => [da_pessoa('residencial'), nao_tem('auto')],
    'auto_e_residencial_sem_vida' => [da_pessoa('auto'), da_pessoa('residencial'), nao_tem('vida')],
    'empresa_auto_sem_empresarial' => [da_empresa_sem('auto', 'empresarial'), nao_tem('empresarial')],
    # O empresarial sem empresa ligada (a conta sem o cadastro de empresas) também é de uma empresa.
    'empresarial_sem_vida' => ["(#{da_empresa_sem('empresarial', 'vida')} OR #{da_pessoa('empresarial')})", nao_tem('vida')]
  }.transform_values { |condicoes| condicoes.join(' AND ') }.freeze
  DOS_SEGUROS = "FROM carteira_apolices WHERE #{TEM} GROUP BY carteira_apolices.contact_id".freeze
  # { id => condição sobre `contacts` }, como os outros grupos da lista de pessoas.
  GRUPOS = CONDICOES.transform_values do |condicao|
    "contacts.id IN (SELECT carteira_apolices.contact_id #{DOS_SEGUROS} HAVING #{condicao})"
  end.freeze
  # Todas numa leitura só dos seguros da conta: uma linha por pessoa, uma coluna por oportunidade.
  DE_CADA_PESSOA = "SELECT carteira_apolices.contact_id, #{CONDICOES.map { |id, condicao| "#{condicao} AS #{id}" }.join(', ')} #{DOS_SEGUROS}".freeze

  def self.cortes(account)
    hoje = Carteira::Selo.hoje(account)
    { hoje: hoje, ha_um_ano: hoje - RENOVADO_VALE_POR, conta_da_carteira: account.id }
  end

  def initialize(account)
    @account = account
  end

  # [{ id:, pessoas: }], só as que têm alguém. Conta sobre a base da lista de pessoas: o número daqui é o da lista que abre.
  def call
    ids = CONDICOES.keys
    contagens = com_seguro.pick(*ids.map { |id| Arel.sql("COUNT(*) FILTER (WHERE oportunidades.#{id})") })
    ids.zip(contagens).filter_map { |id, pessoas| { id: id, pessoas: pessoas } if pessoas.positive? }
  end

  private

  def com_seguro
    de_cada_pessoa = ActiveRecord::Base.sanitize_sql_array([DE_CADA_PESSOA, self.class.cortes(@account)])
    Relacionamentos::ConsultaDePessoas.base(@account)
                                      .joins("INNER JOIN (#{de_cada_pessoa}) oportunidades ON oportunidades.contact_id = contacts.id")
  end
end
