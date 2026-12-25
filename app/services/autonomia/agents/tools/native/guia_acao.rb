# O Guia PROPONDO uma mudança na conta (issue #568).
#
# Desde a #855, só para o que NÃO tem desfazer (`Acoes::SEM_DESFAZER`):
# mensagem para cliente, campanha, credencial, importação. O resto o Guia
# executa direto, com `executar_acao`.
#
# Esta ferramenta não executa nada, e isso não é detalhe de implementação: é a
# proteção. Ela monta o pedido, confere que a pessoa pode fazer aquilo, e devolve
# a frase que ela vai ler. A tela mostra o resumo com os botões, e só o clique
# em Confirmar chama o endpoint que grava — por outra rota, noutro request.
#
# Antes isto era decidido por um modelo separado, em paralelo à redação da
# resposta: o texto e o botão discordavam na tela ("não consigo fazer isso por
# você" com o Confirmar logo abaixo). Agora quem propõe é quem escreve.
class Autonomia::Agents::Tools::Native::GuiaAcao < Autonomia::Agents::Tools::Native::Base
  class << self
    # #2918: ESCREVE (propõe uma mudança na conta (o cartão com o Confirmar)). Nas rodadas das prontas, a que escreve roda uma vez por turno.
    def escreve? = true

    def slug
      'propor_acao'
    end

    # #861 — o que pode ir para o registro de diagnóstico, com valor.
    def args_registraveis
      %w[acao descricao]
    end

    def description
      'Prepara, para a pessoa confirmar na tela, uma ação que NÃO tem desfazer: enviar mensagem a cliente, ' \
        'disparar campanha, trocar credencial, importar em lote. NÃO executa: a tela mostra o resumo com ' \
        'Confirmar e Cancelar logo abaixo da sua resposta. Todo o resto você faz direto com executar_acao. ' \
        'Vale para qualquer pessoa da conta: a plataforma confirma com a permissão de quem clica.'
    end

    def params
      [
        { 'name' => 'acao', 'type' => 'string',
          'description' => 'A ação, em linguagem de rota, exatamente como está no catálogo que você ' \
                           'recebeu: "POST crm/pipelines", "PATCH inboxes/:id", "DELETE labels/:id".' },
        { 'name' => 'descricao', 'type' => 'string',
          'description' => 'UMA frase curta, no idioma da pessoa, dizendo o que vai acontecer — é o que ' \
                           'ela lê antes de confirmar. Nunca suavize: apagar se diz apagar.' },
        { 'name' => 'caminho_json', 'type' => 'string', 'required' => false,
          'description' => 'Preenche os ":id" da rota, como objeto JSON: {"id":"12"}. Sem isso, alterar ' \
                           'ou apagar não tem como apontar para o registro certo.' },
        { 'name' => 'corpo_json', 'type' => 'string', 'required' => false,
          'description' => 'Os campos a gravar, como objeto JSON, montados pelo que formato_da_acao ' \
                           'devolveu para esta ação, e só valores que a pessoa disse.' }
      ]
    end
  end

  def call
    return recusa_sem_contexto if @operador.nil?

    caminho = objeto('caminho_json')
    @no_lugar_de = caminho.delete(::Autonomia::Guide::CartaoAberto::NO_LUGAR_DE)
    dados = { caminho: caminho, corpo: objeto('corpo_json'), descricao: @params['descricao'].to_s }
    nao_lidos = ids_nao_lidos(dados)
    @operador.tentativas.tentar(self.class.slug, @params['acao'].to_s, dados[:caminho], dados[:corpo], nao_lidos) do
      preparar(dados, nao_lidos)
    end
  end

  private

  def preparar(dados, nao_lidos)
    return tem_volta if conhecida_com_volta?(@params['acao'].to_s, dados)
    return sem_leitura(nao_lidos) if nao_lidos.any?

    dados = ::Autonomia::Guide::CartaoDaCampanha::CaixaDoPedido
            .new(@operador.account, @params['acao'], @operador.account_user).completar(dados)
    propor(nome: @params['acao'].to_s, dados: dados, descricao: @operador.acoes.descrever(@params['acao'].to_s, dados))
  rescue ::Autonomia::Guide::Acoes::CorpoForaDoFormato => e
    # A ação existe; o que falta corrigir é o corpo. A recusa já traz o formato.
    e.message
  rescue ::Autonomia::Guide::Acoes::Recusada => e
    # A recusa da própria plataforma, em português, volta PARA O MODELO — que
    # pergunta o que falta em vez de prometer o que não vai acontecer.
    "#{e.message}#{vizinhas}"
  end

  def propor(proposta)
    duvida = @operador.em_duvida(proposta, @no_lugar_de)
    return ja_existe(**duvida) if duvida

    lugar = @operador.propor(no_lugar_de: @no_lugar_de, **proposta)
    @operador.tentativas.avancou unless lugar[:depois_de]
    confirmada(proposta[:descricao], lugar)
  end

  # Do caminho e do corpo (#934): `ids` e `*_ids` também apontam registro.
  def ids_nao_lidos(dados) = @operador.nao_lidos(dados[:caminho], dados[:corpo], rota: @params['acao'])

  # As ações que EXISTEM para o recurso que ele tentou. O catálogo de escrita
  # tem 16.245 caracteres e não cabe no prompt de toda pergunta; aqui ele chega
  # no único momento em que faz falta — quando o modelo errou o nome —, e só o
  # pedaço que interessa.
  def vizinhas
    existentes = ::Autonomia::Guide::Rotas.vizinhas(@operador.acoes.catalogo, @params['acao'])
    return '' if existentes.blank?

    " Para isto, o que existe é: #{existentes.join(', ')}."
  end

  def objeto(nome)
    texto = @params[nome].to_s.strip
    return {} if texto.blank?

    valores = JSON.parse(texto)
    valores.is_a?(Hash) ? valores.deep_symbolize_keys : {}
  rescue JSON::ParserError
    {}
  end

  # O que o modelo precisa saber depois de propor: está pronto, a tela já mostra
  # os valores, e repetir os valores na resposta empurra o botão para fora da
  # vista de quem vai clicar.
  def confirmada(descricao, lugar)
    return uma_de_cada_vez(descricao, lugar) if lugar[:depois_de]
    return [falta_algo(descricao, lugar), trocada(lugar)].compact.join(' ') if descricao[:conserto]

    o_que_dizer = sozinha?(lugar) ? 'que é só confirmar ali embaixo' : 'quantas são e que ela responde uma de cada vez ali embaixo'
    [preparada(descricao, lugar), trocada(lugar),
     "Responda em UMA frase curta dizendo #{o_que_dizer}; não repita os valores e não diga que você não faz alterações."].compact.join(' ')
  end

  def preparada(descricao, lugar)
    if sozinha?(lugar)
      return "Proposta preparada. A tela já está mostrando \"#{descricao[:frase]}\" com os botões de confirmar e cancelar logo " \
             'abaixo da sua resposta.'
    end

    "Proposta preparada: \"#{descricao[:frase]}\". São #{quantas(lugar)}. A tela mostra uma de cada vez, na ordem, com os " \
      "botões de confirmar e cancelar logo abaixo da sua resposta: respondeu uma, a próxima aparece sozinha.#{a_que_falta(lugar)}"
  end

  # Proposta antes desta, ela já tinha mandado o Guia falar do botão, e agora o primeiro cartão é outro.
  def a_que_falta(lugar)
    ' A que ainda pede algo fica por último: não fale do botão dela.' if lugar[:falta_em_outra]
  end

  # A correção não pode apagar calada o que era outra mudança (#4085).
  def trocada(lugar)
    return if lugar[:no_lugar_de].blank?

    "Ela tomou o lugar de \"#{lugar[:no_lugar_de]}\", que saiu. Se eram duas mudanças, chame propor_acao de novo com as duas no " \
      'mesmo corpo.'
  end

  # Mudança ou mais um envio? O modelo decide pelo que a pessoa pediu, antes de o cartão dela sair ou de a campanha dobrar.
  def ja_existe(marcadas:, abertas:)
    [(ja_marcada(marcadas) if marcadas.any?), (cartao_aberto(abertas) if abertas.any?)].compact.join(' ')
  end

  # O cartão que a pessoa ainda não respondeu (`CartaoAberto`).
  def cartao_aberto(abertas)
    quais = abertas.map { |cartao| "\"#{cartao[:frase]}\" (caminho_json #{{ no_lugar_de: cartao[:id] }.to_json})" }.join('; ')
    "Ainda não preparei: esta campanha já está na tela, esperando a resposta da pessoa: #{quais}. Chame propor_acao de novo com esta, " \
      'igual. Se ela está MUDANDO uma que está na tela, com o caminho_json daquela que ela quer mudar: o cartão antigo sai e fica ' \
      'este no lugar. Se ela quer MAIS UM envio, sem isso no caminho_json: ficam todos.'
  end

  # A pessoa já confirmou esta campanha, e ela ainda vai sair (`JaMarcada`). O modelo decide se é mudança ou outra.
  def ja_marcada(marcadas)
    quais = marcadas.map { |campanha| "\"#{campanha[:nome]}\", para #{campanha[:hora]}. Para mudar: #{como_mudar(campanha)}" }
    "Ainda não preparei: a pessoa já confirmou esta campanha, e ela está marcada. #{quais.join(' ')} Se ela está mudando a que já " \
      'está marcada, faça isso, senão o cliente recebe duas vezes. Se ela quer as duas, chame propor_acao de novo com esta, igual.'
  end

  def como_mudar(campanha)
    registro = campanha.slice(:id).to_json
    unless campanha[:remarca]
      return "esta não se remarca; cancele com executar_acao, POST whatsapp_api_campaigns/:id/cancel e caminho_json #{registro}, " \
             'e chame propor_acao de novo com esta, igual.'
    end

    "use executar_acao com PUT campaigns/:id, caminho_json #{registro} e só o que muda no corpo, a hora com o fuso, como esta."
  end

  # A campanha sem público ou com a mensagem pela metade (#4085): o cartão mostra o que falta e o botão que resolve.
  def falta_algo(descricao, lugar)
    return ninguem_hoje(descricao, lugar) if descricao[:conserto][:mesmo_assim]

    opcoes = descricao[:conserto][:opcoes]
    botao = opcoes ? "um botão para cada número (#{opcoes.pluck(:rotulo).join('; ')})" : "o botão \"#{descricao[:conserto][:rotulo]}\""
    "Ainda não dá para confirmar \"#{descricao[:frase]}\". A tela mostra o que falta e #{botao} #{onde(lugar)}. " \
      "Diga em UMA frase curta o que falta e que #{como_resolver(lugar)}; não diga que está pronto."
  end

  # Duas campanhas a que falta algo: a pessoa completa uma, e o Guia segue com a outra.
  def uma_de_cada_vez(descricao, lugar)
    "Não preparei \"#{descricao[:frase]}\": falta algo nela e em \"#{lugar[:depois_de]}\", que já está na tela, e a pessoa completa " \
      'uma de cada vez. Diga a ela, em uma frase, que esta vem logo depois daquela, e proponha de novo quando for a vez.'
  end

  # A que falta algo fica no fim da fila (`FilaDeAcoes`).
  def onde(lugar)
    return 'logo abaixo da sua resposta' if sozinha?(lugar)

    "por último, depois das outras: são #{quantas(lugar)}, e a pessoa responde uma de cada vez"
  end

  # O primeiro cartão abaixo da resposta é o de outra ação: falar do botão levaria a pessoa a confirmar a errada.
  def como_resolver(lugar)
    return 'é só tocar no botão ou responder aqui' if sozinha?(lugar)

    'antes ela responde ao que está logo abaixo (diga o que é, em poucas palavras); não fale do botão'
  end

  def sozinha?(lugar) = lugar[:total] < 2 && lugar[:esperavam].blank?

  # Com as que já esperavam a resposta da pessoa antes desta pergunta (`TrocaNaFila`).
  def quantas(lugar)
    esperavam = Array(lugar[:esperavam])
    return "#{lugar[:total]} neste turno" if esperavam.empty?

    "#{lugar[:total] + esperavam.size}, com o que já esperava a resposta dela (#{esperavam.map { |frase| "\"#{frase}\"" }.join('; ')}), " \
      'que não se propõe de novo'
  end

  # Com hora marcada dá para deixar assim: a etiqueta pode ganhar gente até lá.
  def ninguem_hoje(descricao, lugar)
    "A tela mostra \"#{descricao[:frase]}\" e o botão \"#{descricao[:conserto][:rotulo]}\" #{onde(lugar)}. " \
      "Diga em UMA frase curta que hoje ninguém receberia e que #{escolher_outras(lugar)}; não diga que está pronto."
  end

  def escolher_outras(lugar)
    sozinha?(lugar) ? 'dá para escolher outras pessoas no botão' : como_resolver(lugar)
  end

  # Alterar ou apagar aponta para UM registro, e o id dele sai de uma leitura da
  # conta — nunca de um número chutado ou digitado. É o que troca a antiga regra
  # "com o nome sozinho eu não aponto" (#593): o nome se resolve lendo.
  def sem_leitura(nao_lidos)
    "Não preparei a ação: #{nao_lidos.map { |nome, valor| "#{nome} #{valor}" }.join(', ')} não veio de nenhuma " \
      'leitura da conta nesta conversa. Leia a conta, ache o registro pelo nome que a pessoa disse e use o id ' \
      'que veio; se houver mais de um, pergunte qual; se não houver, diga que não existe.'
  end

  # Ação fora do catálogo segue para `descrever`, que recusa e lista as vizinhas.
  def conhecida_com_volta?(acao, dados)
    @operador.acoes.catalogo.include?(acao) && @operador.acoes.desfazivel?(acao, dados)
  end

  def tem_volta
    "Não preparei: \"#{@params['acao']}\" tem desfazer. Faça direto com executar_acao; a pessoa pode desfazer " \
      'por 5 dias.'
  end

  def recusa_sem_contexto
    'Não consigo preparar a ação agora porque não sei quem está pedindo. Explique como a pessoa faz na tela.'
  end
end
