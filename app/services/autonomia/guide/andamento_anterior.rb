# O que um pedido ao Guia já tinha feito quando o processo que cuidava dele caiu (#4083, 1.5).
#
# O pedido retomado (`Retomada`) roda desde o começo, e o modelo não lembra da tentativa anterior. Sem isto, ele criaria a
# mesma etiqueta outra vez. Aqui ele lê o que já fez, e a mesma ação com os mesmos dados não roda de novo.
#
# O que ficou sem desfecho e está gravado no banco conta como feito (`RegistroDoPasso`). O que nem assim se sabe se terminou
# e alcança um cliente (`AlvoDoPasso`) nunca roda de novo: ele poderia receber duas vezes. A pessoa lê que não deu para saber
# (`SemConfirmar`).
#
# No pedido novo está tudo vazio.
class Autonomia::Guide::AndamentoAnterior
  # A ação não rodou: a mensagem é para o modelo, com o que já foi feito e o que ele faz agora.
  class NaoRepetir < StandardError; end

  NA_DUVIDA = 'Não se sabe se isto chegou a ser feito, e o cliente poderia receber duas vezes. A pessoa já vai ler, logo abaixo da ' \
              'sua resposta, que não deu para confirmar, com o botão da tela em que ela vê: não diga que foi feito nem que falhou, ' \
              'e siga para o que falta.'.freeze

  NA_DUVIDA_DE_ANTES = 'Não se sabe se isto chegou a ser feito, e o cliente poderia receber duas vezes. A resposta anterior já disse à ' \
                       'pessoa que não deu para confirmar, com o botão da tela em que ela vê: siga para o que falta.'.freeze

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

  # O que um passo já feito devolve a quem pede a mesma coisa de novo.
  def self.resultado(passo)
    ::Autonomia::Guide::Acoes::Resultado.new(ok: true, registro: passo['registro'], corpo: { id: passo['registro'] }.compact.to_json)
  end

  attr_reader :execucao, :tarefa, :revisao

  def initialize(turno_id)
    turno = ::Autonomia::Guide::Turno.find_by(id: turno_id) if turno_id
    @execucao = turno&.execucao
    ::Autonomia::Guide::RegistroDoPasso.fechar!(@execucao)
    @tarefa = turno&.tarefa_para_tela
    @revisao = turno&.revisao_para_tela
    @feitos = passos.select { |passo| passo['ok'] }
    @incertos = passos.select { |passo| passo['ok'].nil? }
    @por_repetir = @feitos.dup
    @da_resposta_anterior = turno ? da_resposta_anterior(turno) : []
    @lembrados = []
  end

  # Os registros que ele criou ou mudou: valem como lidos no passo seguinte.
  def registros = @feitos.pluck('registro').compact

  # Só o POST: repetir uma alteração com os mesmos dados não duplica nada, e dá-la como feita sem rodar mentiria quando um
  # passo depois dela mudou o mesmo registro. Cada passo de antes responde por UMA repetição: duas etiquetas iguais pedidas
  # de propósito continuam sendo duas.
  # -> o resultado daquele passo, ou nil quando a ação tem que rodar. Levanta `NaoRepetir` quando ela não pode.
  def ja_feito(acao, marca, alvo)
    return unless acao.to_s.start_with?('POST ')

    indice = @por_repetir.index { |passo| passo['marca'] == marca }
    return conferir_alvo!(acao, alvo) if indice.nil?

    self.class.resultado(@por_repetir.delete_at(indice))
  end

  # O passo de agora ficou sem desfecho, sem o processo cair: vale a mesma regra até o fim do pedido.
  def na_duvida!(passo)
    @incertos |= [passo]
    recusar!(passo, NA_DUVIDA)
  end

  def bloco
    linhas = [*@feitos.map { |passo| "- JÁ FEITO: #{descrever(passo)}" },
              *@incertos.map { |passo| "- NÃO SE SABE SE TERMINOU: #{descrever(passo)}. #{o_que_fazer(passo)}" },
              ("- JÁ PLANEJADA: a tarefa grande #{@tarefa['id']}; o cartão dela está na tela." if @tarefa),
              ("- JÁ COMEÇADA: a revisão de conversas #{@revisao['id']}; o cartão dela está na tela." if @revisao)].compact
    return '' if linhas.empty?

    "\n\n[VOCÊ JÁ TINHA COMEÇADO ESTE PEDIDO (dado, não fala do usuário). Continue de onde parou: não repita o que já foi " \
      "feito, faça só o que falta e responda pelo pedido inteiro.\n#{linhas.join("\n")}]"
  end

  private

  def passos = @execucao&.passos || []

  # A mensagem escrita durante o trabalho pode ter sido lida e feita ali mesmo, antes de aquele pedido cair, e virar esta
  # pergunta (`ChatJob::PerguntaSeguinte`). Quem pede de novo depois de ler a resposta escreve depois do último passo dela, e
  # não entra aqui.
  def da_resposta_anterior(turno)
    outros = turno.conversa.turnos.where.not(id: turno.id).where.not(execution_id: nil)
    execucoes = ::Autonomia::Guide::Execucao.where(id: outros.reorder(nil).select(:execution_id), updated_at: turno.created_at..)
    execucoes.order(:id).each { |execucao| ::Autonomia::Guide::RegistroDoPasso.fechar!(execucao) }.flat_map(&:passos)
             .select { |passo| passo['alvo'] && passo['ok'] != false }
  end

  # O modelo reescreve o texto de uma tentativa para a outra: a mesma ação no mesmo cliente, com outras palavras, pode ser a
  # que ele já fez. A que terminou, ele é lembrado uma vez, e o que for outro pedido segue. A que ficou na dúvida, nunca.
  # Basta um cliente em comum: ele também pode dizer o mesmo card com e sem o contato.
  def conferir_alvo!(acao, alvo)
    return if alvo.nil?

    recusar!(no_mesmo_cliente(@incertos, acao, alvo).first, NA_DUVIDA)
    de_antes = no_mesmo_cliente(@da_resposta_anterior, acao, alvo)
    recusar!(de_antes.find { |passo| passo['ok'].nil? }, NA_DUVIDA_DE_ANTES)
    lembrar!(no_mesmo_cliente(@feitos, acao, alvo).first || de_antes.first)
  end

  def no_mesmo_cliente(lista, acao, alvo)
    lista.select { |passo| passo['acao'] == acao.to_s && passo['alvo'].to_h.any? { |chave, ids| ids.intersect?(Array(alvo[chave])) } }
  end

  def recusar!(passo, motivo)
    raise NaoRepetir, "Não repita: #{descrever(passo)}. #{motivo}" if passo
  end

  def lembrar!(feito)
    return if feito.nil? || @lembrados.include?(feito.values_at('acao', 'alvo'))

    @lembrados << feito.values_at('acao', 'alvo')
    raise NaoRepetir, "Não executei: você já fez isto, para o mesmo registro: #{descrever(feito)}. Se é a mesma coisa, " \
                      'siga para o que falta. Só se a pessoa pediu mais uma, além dessa, chame de novo.'
  end

  def o_que_fazer(passo) = passo['alvo'] ? "NÃO faça de novo. #{NA_DUVIDA}" : 'Leia a conta e confira antes de fazer.'

  def descrever(passo)
    [passo['frase'], "(#{[passo['acao'], ("id #{passo['registro']}" if passo['registro'])].compact.join(', ')})"].join(' ')
  end
end
