# O que um pedido ao Guia já tinha feito quando o processo que cuidava dele caiu (#4083, 1.5).
#
# O pedido retomado (`Retomada`) roda desde o começo, e o modelo não lembra da tentativa anterior. Sem isto, ele criaria a
# mesma etiqueta outra vez. Aqui ele lê o que já fez, e a mesma ação com os mesmos dados não roda de novo.
#
# No pedido novo está tudo vazio.
class Autonomia::Guide::AndamentoAnterior
  # A ação e os dados dela, num resumo: é o que diz que é a mesma, sem guardar o conteúdo.
  def self.marca(acao, dados)
    Digest::SHA256.hexdigest([acao.to_s, em_ordem(dados[:caminho]), em_ordem(dados[:corpo])].to_json)
  end

  # O modelo pode escrever os mesmos campos em outra ordem.
  def self.em_ordem(valor)
    case valor
    when Hash then valor.map { |chave, dentro| [chave.to_s, em_ordem(dentro)] }.sort_by(&:first)
    when Array then valor.map { |item| em_ordem(item) }
    else valor
    end
  end

  attr_reader :execucao, :tarefa, :revisao

  def initialize(turno_id)
    turno = ::Autonomia::Guide::Turno.find_by(id: turno_id) if turno_id
    @execucao = turno&.execucao
    @tarefa = turno&.tarefa_para_tela
    @revisao = turno&.revisao_para_tela
    @feitos = passos.select { |passo| passo['ok'] }
    @incertos = passos.select { |passo| passo['ok'].nil? }
    @por_repetir = @feitos.dup
  end

  # Os registros que ele criou ou mudou: valem como lidos no passo seguinte.
  def registros = @feitos.pluck('registro').compact

  # Só o que CRIA: repetir uma alteração com os mesmos dados não duplica nada, e dá-la como feita sem rodar mentiria
  # quando um passo depois dela mudou o mesmo registro. Cada passo de antes responde por UMA repetição: duas etiquetas
  # iguais pedidas de propósito continuam sendo duas.
  # -> o resultado daquele passo, ou nil quando a ação tem que rodar.
  def ja_feito(acao, marca)
    return unless cria?(acao)

    indice = @por_repetir.index { |passo| passo['marca'] == marca }
    return if indice.nil?

    registro = @por_repetir.delete_at(indice)['registro']
    ::Autonomia::Guide::Acoes::Resultado.new(ok: true, registro: registro, corpo: { id: registro }.compact.to_json)
  end

  def bloco
    linhas = [*@feitos.map { |passo| "- JÁ FEITO: #{descrever(passo)}" },
              *@incertos.map { |passo| "- NÃO SE SABE SE TERMINOU: #{descrever(passo)}. Leia a conta e confira antes de fazer." },
              ("- JÁ PLANEJADA: a tarefa grande #{@tarefa['id']}; o cartão dela está na tela." if @tarefa),
              ("- JÁ COMEÇADA: a revisão de conversas #{@revisao['id']}; o cartão dela está na tela." if @revisao)].compact
    return '' if linhas.empty?

    "\n\n[VOCÊ JÁ TINHA COMEÇADO ESTE PEDIDO (dado, não fala do usuário). Continue de onde parou: não repita o que já foi " \
      "feito, faça só o que falta e responda pelo pedido inteiro.\n#{linhas.join("\n")}]"
  end

  private

  def passos = @execucao&.passos || []

  # `POST labels` cria; `POST conversations/:id/toggle_status` muda o registro do caminho.
  def cria?(acao)
    verbo, caminho = acao.to_s.split(' ', 2)
    verbo == 'POST' && caminho.to_s.split('/').exclude?(':id')
  end

  def descrever(passo)
    [passo['frase'], "(#{[passo['acao'], ("id #{passo['registro']}" if passo['registro'])].compact.join(', ')})"].join(' ')
  end
end
