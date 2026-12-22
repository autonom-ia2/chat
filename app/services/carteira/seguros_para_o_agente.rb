# Os seguros de um CPF já confirmado (Carteira::ClienteDoNumero), na forma que o agente lê para responder ao cliente (#4030).
# Só o que a corretora tem guardado. Sai o que o cliente pode ouvir sobre o próprio seguro; não saem o CPF, o nascimento,
# a placa, o CEP, a renovação por dentro (card, etapa, quem cuida) nem o nome da ficha, que pode ser outra pessoa.
#
# O renovado sai quando a apólice nova também está aqui; se a nova ainda não tem dono (a escrita à mão nasce sem ele), ele
# fica, dizendo que já foi renovado. O cancelado e o vencido aparecem com a situação deles, só do último ano: o cliente
# pergunta por eles, e o agente não pode dizer que não existem.
class Carteira::SegurosParaOAgente
  MAXIMO = 10
  ANTIGO = 1.year
  SITUACAO = { Carteira::Selo::ATIVO => 'valendo', Carteira::Selo::EM_RENOVACAO => 'valendo, com a renovação em andamento',
               Carteira::Selo::RENOVADO => 'já renovado: a apólice nova está com a equipe', Carteira::Selo::VENCIDO => 'venceu',
               Carteira::Selo::CANCELADO => 'cancelado' }.freeze
  ORDEM = [Carteira::Selo::ATIVO, Carteira::Selo::EM_RENOVACAO, Carteira::Selo::RENOVADO, Carteira::Selo::VENCIDO, Carteira::Selo::CANCELADO].freeze

  def initialize(account, documento)
    @account = account
    @documento = documento
    @hoje = Carteira::Selo.hoje(account)
  end

  # -> [{ tipo:, seguradora:, ... }], o que está valendo primeiro.
  def call
    apolices = Carteira::Apolice.where(account_id: @account.id, dono_documento: @documento, fim_vigencia: (@hoje - ANTIGO)..).to_a
    trocadas = apolices.filter_map(&:apolice_anterior_id)
    em_ordem(apolices.reject { |apolice| trocadas.include?(apolice.id) }).first(MAXIMO).map { |apolice| linha(apolice) }
  end

  private

  def em_ordem(apolices)
    apolices.sort_by { |apolice| [ORDEM.index(selo(apolice)), apolice.fim_vigencia, apolice.id] }
  end

  def linha(apolice)
    { tipo: apolice.tipo, ramo: apolice.ramo_original, seguradora: apolice.seguradora, numero_da_apolice: apolice.numero,
      o_que_esta_segurado: apolice.bem, comeca: apolice.inicio_vigencia&.iso8601, termina: apolice.fim_vigencia.iso8601,
      situacao: SITUACAO.fetch(selo(apolice)), dias_para_terminar: dias(apolice),
      preco_total_em_reais: Carteira::Campos.em_reais(apolice.valor_centavos), feito_em_outra_corretora: apolice.de_fora || nil }.compact
  end

  def dias(apolice)
    Carteira::Selo.dias(apolice, hoje: @hoje) if apolice.cancelado_em.nil? && apolice.fim_vigencia >= @hoje
  end

  def selo(apolice)
    Carteira::Selo.de(apolice, hoje: @hoje)
  end
end
