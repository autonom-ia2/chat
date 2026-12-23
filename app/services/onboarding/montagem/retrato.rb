# A conta do jeito que a tela dos primeiros passos mostra (#4087): o que está gravado agora, e não o que foi proposto. É
# também o que encontra quem volta no meio.
class Onboarding::Montagem::Retrato
  # O que a tela precisa da empresa. O texto do site não sai daqui.
  def self.empresa(dados)
    dados = dados.to_h.stringify_keys
    dados.slice('nome', 'atividade', 'cidade', 'uf', 'site', 'conta', 'cnpj').compact_blank
  end

  def initialize(account)
    @account = account
    @ficha = Onboarding::Montagem::Ficha.new(account)
  end

  def to_h
    { empresa: self.class.empresa(@ficha.empresa).presence, montado: montado? ? montado : nil }
  end

  private

  def montado?
    proposta.present?
  end

  def proposta
    @ficha.proposta.to_h
  end

  def montado
    conta = Onboarding::Montagem::Montador.montado(@account)
    { ramo: proposta['ramo'], funil: funil(conta.funil), etiquetas: etiquetas(conta.etiquetas), horario: proposta['horario'],
      agente: conta.agente && { id: conta.agente.id, nome: conta.agente.name } }
  end

  def funil(funil)
    return if funil.nil?

    { id: funil.id, nome: funil.name, etapas: funil.stages.order(:position, :id).pluck(:name), exemplo: proposta.dig('funil', 'exemplo') }
  end

  # Com a mensagem de exemplo, quando foi o Guia que criou.
  def etiquetas(etiquetas)
    exemplos = Array(proposta['etiquetas']).index_by { |dados| Onboarding::Montagem::Montador.titulo(dados['nome']) }
    etiquetas.map do |etiqueta|
      dados = exemplos[etiqueta.title].to_h
      { id: etiqueta.id, nome: dados['nome'] || etiqueta.title, cor: etiqueta.color, exemplo: dados['exemplo'] }.compact
    end
  end
end
