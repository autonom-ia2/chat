# O Guia LEVANDO a pessoa até a tela (issue #590).
#
# O botão "ir para a tela" saía do fluxo do manual mais parecido com a pergunta,
# e o painel montava a rota só com o id da conta. Tela de UMA caixa, UMA
# conversa ou UM agente nunca tinha botão: a rota não fechava e ele sumia calado.
#
# Quem sabe qual caixa é o modelo — ele leu a conta. Aqui ele diz a tela e os
# ids, `Guide::Telas` confere contra o mapa, e o painel monta o botão. Não abre
# nada sozinha: a pessoa clica, e a guarda da rota aplica a permissão dela.
class Autonomia::Agents::Tools::Native::GuiaTela < Autonomia::Agents::Tools::Native::Base
  class << self
    # #2918: LÊ (monta o botão para a tela, sem gravar nada). Nas rodadas das prontas, a que escreve roda uma vez por turno.
    def escreve? = false

    def slug
      'mostrar_tela'
    end

    # #861 — o que pode ir para o registro de diagnóstico, com valor.
    def args_registraveis
      %w[tela parametros_json]
    end

    def description
      'Põe, abaixo da sua resposta, o botão que leva a pessoa até a tela certa. O mesmo botão sai do campo `telas` da ' \
        'resposta final, sem esta chamada: prefira o campo, e a pessoa recebe a resposta antes. Chame só se precisar ' \
        'saber, antes de responder, se a tela abre para ela. Não navega sozinha: a pessoa clica.'
    end

    def params
      [
        { 'name' => 'tela', 'type' => 'string',
          'description' => 'O nome da rota, exatamente como está no campo "rota" ou "nav_target" dos ' \
                           'fluxos que você recebeu (ex.: "settings_inbox_show").' },
        { 'name' => 'parametros_json', 'type' => 'string', 'required' => false,
          'description' => 'Preenche os ":" do endereço da rota, como objeto JSON, com os nomes do ' \
                           'endereço: para ".../inboxes/:inboxId/:tab?", {"inboxId":"12","tab":"business-hours"}. ' \
                           'O id da conta não precisa. Deixe vazio quando o endereço não tiver ":".' },
        { 'name' => 'destaque', 'type' => 'string', 'required' => false,
          'description' => 'O campo "highlight" do fluxo, quando houver: o elemento da tela que fica ' \
                           'em destaque depois do clique.' },
        { 'name' => 'rotulo', 'type' => 'string', 'required' => false,
          'description' => 'O nome curto da tela, como a pessoa vê no menu — com acento (ex.: "Caixas ' \
                           'de entrada", "Contatos", "Campanhas de WhatsApp Oficial"). Até 40 ' \
                           'caracteres. Sem isto, o botão vem sem nome ("Ir para a tela").' }
      ]
    end
  end

  # Nome curto do menu, não frase: acima disso corta.
  MAX_ROTULO = 40

  def call
    return recusa_sem_contexto if @operador.nil?

    destino = telas.destino(@params['tela'], parametros, @params['destaque'],
                            permissoes: Array(@operador.account_user&.permissions))
    nao_lidos = @operador.nao_lidos(destino[:params])
    return sem_leitura(nao_lidos) if nao_lidos.any?

    return ja_mostrada unless @operador.mostrar(destino.merge(rotulo: rotulo))

    "Pronto: o botão para a tela já aparece logo abaixo da sua resposta. Não escreva o endereço nem um link.#{registros}"
  rescue ::Autonomia::Guide::Telas::Recusada => e
    e.message
  end

  private

  # Limpo — quebra de linha e espaço repetido viram um espaço só, sem espaço
  # nas pontas — e cortado em 40. `nil` quando o modelo não mandou nada: o
  # front cai no rótulo genérico (#636).
  def rotulo
    texto = @params['rotulo'].to_s.split.join(' ')
    texto.present? ? texto[0, MAX_ROTULO] : nil
  end

  # `Contexto#mostrar` devolve `false` quando descarta: a mesma tela já tinha
  # botão nesta resposta, ou já são 5 (revisão #637 do PR). Sem isto o modelo
  # lia "Pronto" para um botão que não foi criado — e a pessoa não via nada.
  def ja_mostrada
    'Não montei um botão novo: essa tela já tem botão nesta resposta, ou você já chamou ' \
      'mostrar_tela cinco vezes. Não repita a mesma tela; se for outra, chame de novo com o nome dela.'
  end

  def telas
    ::Autonomia::Guide::Telas.padrao
  end

  def sem_leitura(nao_lidos)
    "Não montei o botão: #{nao_lidos.map { |nome, valor| "#{nome} #{valor}" }.join(', ')} não veio de nenhuma " \
      'leitura da conta nesta conversa. Leia a conta para confirmar que o registro existe; se não existir, ' \
      'diga isso à pessoa.'
  end

  # Levou à lista, mas a pessoa pode ter falado de UM registro dela. O modelo
  # lê isto e, se for o caso, chama de novo com a tela do registro — vale a
  # última chamada.
  def registros
    abaixo = telas.de_um_registro(@params['tela'])
    return '' if abaixo.empty?

    " Se ela falou de UM registro específico, existe a tela dele: #{abaixo.join('; ')}. " \
      'Nesse caso, leia a conta para achar o id e chame de novo com essa tela.'
  end

  def parametros
    texto = @params['parametros_json'].to_s.strip
    return {} if texto.blank?

    valores = JSON.parse(texto)
    valores.is_a?(Hash) ? valores : {}
  rescue JSON::ParserError
    {}
  end

  def recusa_sem_contexto
    'Não consigo montar o botão agora porque não sei quem está perguntando. Diga o caminho pelo menu.'
  end
end
