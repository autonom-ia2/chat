# O QUE SÓ A LIA (o Agente de Cotação) TEM NO MODEL.
#
# As ferramentas da base (#3504): as do deploy na Lia (`QuoteAgent::Builder.ferramentas_mantidas`), as escolhidas nos
# demais; a agenda e o cartão da página se somam a elas em `Agent#ferramentas_nativas`.
#
# O NOME DA LIA É UM SÓ (#3518). A Lia se apresenta com o `nome_agente` das escolhas da corretora
# (`config['agente_de_cotacao']`, lido a cada turno por `QuoteAgent::Builder.instrucao_do_principal`), e o painel
# mostra a coluna `name`. Até aqui as
# duas só andavam juntas na criação: trocar o nome em "Foto e nome" (o PATCH comum do agente) mudava o painel, e a Lia
# seguia se apresentando com o nome antigo. Agora toda troca do nome da Lia, por qualquer caminho, leva o nome novo às
# escolhas no mesmo save, e recusa o nome com um marcador da instrução dentro (ele mudaria o texto que o modelo lê) ou
# maior que o da criação.
# Só na troca: na criação, o Builder grava os dois juntos, já conferidos.
module Autonomia::Agents::AgenteDeCotacao
  extend ActiveSupport::Concern

  included do
    validate :nome_da_lia_sem_marcador, if: :nome_da_lia_muda?
    before_update :levar_nome_da_lia_as_escolhas, if: :nome_da_lia_muda?
  end

  # As que valem antes da agenda e dos cartões: as do deploy no Agente de Cotação
  # (`QuoteAgent::Builder.ferramentas_mantidas`); as do modelo no contratado; as escolhidas nos demais.
  def ferramentas_da_base
    ::Autonomia::Insurance::QuoteAgent::Builder.ferramentas_mantidas(self) ||
      ::Autonomia::Agents::Contratados.ferramentas(self) || native_tool_slugs
  end

  private

  def nome_da_lia_muda?
    persisted? && agent_type == 'insurance_quote' && will_save_change_to_name?
  end

  # O mesmo que a criação confere no nome (`Escolhas.conferir_dados!`): sem marcador e no tamanho. Um nome maior
  # passaria aqui e voltaria recusado na próxima troca do nome. A troca das outras escolhas não o confere (#3574).
  def nome_da_lia_sem_marcador
    errors.add(:name, :invalid) if ::Autonomia::Insurance::QuoteAgent::Escolhas.marcador_dentro?(name)
    maximo = ::Autonomia::Insurance::QuoteAgent::Builder::MAX_NOME
    errors.add(:name, :too_long, count: maximo) if name.to_s.strip.length > maximo
  end

  # A Lia de antes de #380, sem escolhas guardadas, lê a coluna: não há o que levar.
  # Lê o `config` do banco sob a trava da linha (o save já está numa transação): o objeto em memória pode ter sido lido
  # antes de outra gaveta gravar (as escolhas, as perguntas), e regravá-lo inteiro apagaria o que ela gravou. Só a chave
  # das escolhas muda; o resto vem do banco, ou do que este mesmo save muda no `config`. As escolhas também: quando o
  # mesmo save troca o nome e a corretora (`DadosDaCorretora`), as escolhas novas são as dele, não as do banco.
  def levar_nome_da_lia_as_escolhas
    chave = ::Autonomia::Insurance::QuoteAgent::Builder::ESCOLHAS_DA_CORRETORA
    base = com_o_que_este_save_muda(self.class.where(id: id).lock.pick(:config).to_h)
    escolhas = base[chave]
    return unless escolhas.is_a?(Hash)

    self.config = base.merge(chave => escolhas.merge('nome_agente' => name.to_s.strip))
  end

  # O `config` do banco com as chaves que este save muda (as que mudaram em memória desde a leitura).
  def com_o_que_este_save_muda(no_banco)
    return no_banco unless will_save_change_to_config?

    lido = config_in_database.to_h
    agora = config.to_h
    mudadas = (lido.keys | agora.keys).reject { |chave| lido[chave] == agora[chave] }
    no_banco.merge(agora.slice(*mudadas)).except(*(mudadas - agora.keys))
  end
end
