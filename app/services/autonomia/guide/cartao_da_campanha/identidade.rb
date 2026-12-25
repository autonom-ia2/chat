# Qual campanha é a de um cartão, para saber se dois cartões mandam a mesma coisa (#4085). A que já existe é a do registro. A
# nova é a de mesmo nome na mesma caixa, ou a que manda a mesma mensagem às mesmas pessoas na mesma hora: quando a pessoa não
# dá um nome, o Guia inventa um em cada conversa. O mesmo nome para outras pessoas é outra campanha: ela pediu as duas.
#
# `marca` é o que fica guardado de uma campanha confirmada: do que ela diz, só o resumo cifrado; de para quem, só os números das
# etiquetas ou da lista.
class Autonomia::Guide::CartaoDaCampanha::Identidade
  attr_reader :marca

  # nil quando a ação não manda campanha.
  def self.de(acao)
    new(marcar(acao)) if ::Autonomia::Guide::CartaoDaCampanha::Leitura::MANDAM.include?(acao['nome'])
  end

  def self.marcar(acao)
    campos = ::Autonomia::Guide::OutrasConversas.campos(acao)
    { 'id' => acao.dig('dados', 'caminho', 'id').presence&.to_s, 'nome' => campos['title'].presence&.to_s, 'caixa' => campos['inbox_id'].to_s,
      'conteudo' => ::Autonomia::Guide::CartaoDaCampanha::Conteudo.new(acao, campos).resumo, 'hora' => hora(acao, campos)&.iso8601,
      'publico' => publico(acao, campos) }.compact
  end

  def self.publico(acao, campos)
    ::Autonomia::Guide::CartaoDaCampanha::Publico.escolhido(campos['audience'], acao.dig('dados', 'corpo', 'campaign_import_id'))
  end

  # A que o cartão mostrou, já no fuso em que a campanha é lida.
  def self.hora(acao, campos)
    Time.zone.parse((acao.dig('descricao', 'marcada', 'ate') || campos['scheduled_at']).to_s)
  rescue ArgumentError
    nil
  end

  def initialize(marca)
    @marca = marca
  end

  def mesma?(outra)
    return false if outra.nil?
    return marca['id'] == outra.marca['id'] if marca['id'] || outra.marca['id']

    marca['caixa'] == outra.marca['caixa'] && (mesmo_nome?(outra) || (mesmo_conteudo?(outra) && hora_futura == outra.hora_futura))
  end

  # A mesma, ou a mesma mensagem às mesmas pessoas em outra hora, que pode ser ela remarcada. Não decide nada: só avisa o Guia
  # (`JaMarcada`).
  def pode_ser?(outra) = mesma?(outra) || (marca['caixa'] == outra.marca['caixa'] && mesmo_conteudo?(outra))

  # Só entre campanhas novas: a que já existe é uma só, com qualquer público.
  def outro_publico?(outra)
    marca['id'].nil? && ::Autonomia::Guide::CartaoDaCampanha::Publico.outro?(marca['publico'], outra.marca['publico'])
  end

  # nil: é para agora, ou a hora já passou.
  def hora_futura
    hora = Time.zone.parse(marca['hora'].to_s)
    hora if hora&.future?
  end

  private

  # Guardado como a campanha foi criada, para achá-la na conta; o espaço a mais não faz dela outra.
  def mesmo_nome?(outra)
    marca['nome'].present? && marca['nome'].strip == outra.marca['nome'].to_s.strip && !outro_publico?(outra)
  end

  def mesmo_conteudo?(outra) = marca['conteudo'].present? && marca['conteudo'] == outra.marca['conteudo']
end
