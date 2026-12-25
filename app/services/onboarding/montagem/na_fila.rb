# O trabalho do primeiro acesso fora da requisição (#4087, `Crm::Ai::InteractiveOperation`): ler a empresa leva até 10 s
# e a IA pode levar mais, e o rack-timeout de produção corta em 15. A tela pede uma etapa por vez e busca o resultado em
# GET ai_requests/:id.
#
#   empresa   {}, { candidata: posição na lista } ou { conta: 'o que a pessoa respondeu' } => { situacao:, achadas: [...] },
#             com `nao_abriu` ('cnpj' ou 'site') quando ela só mandou isso e não deu para ler
#   montar    {}                                                            => a conta montada (`Montagem::Retrato`)
#   corrigir  { pedido: }                                                   => a conta montada, com `fala`, `mudou` e `outra_empresa`
#   conectar  { pedido:, tela:, oficial:, no_celular: }                     => { ir:, numero:, fala: }, ou o mesmo que `corrigir`
#   conectou  { caixa: id }                                                 => {}: o horário da empresa passa a valer na caixa
#   ensaiar   {}                                                            => { falas: [{ pergunta, resposta }] }
module Onboarding::Montagem::NaFila
  OPERACAO = 'primeiros_passos'.freeze
  ETAPAS = %w[empresa montar corrigir conectar conectou ensaiar].freeze
  FLAG = 'primeiros_passos_conversados'.freeze

  module_function

  def liberada?(account, account_user)
    account.feature_enabled?(FLAG) && account_user&.administrator? == true
  end

  def autorizar!(contexto)
    raise Pundit::NotAuthorizedError unless liberada?(*contexto.values_at(:account, :account_user))
  end

  def executar(contexto, inputs)
    etapa = inputs.fetch(:etapa)
    raise ArgumentError, 'etapa' unless ETAPAS.include?(etapa)

    Etapas.new(contexto, inputs).public_send(etapa)
  end

  # "Não é a minha empresa": a montagem e as anotações do Guia deixam de valer juntas, com a conta travada: nada do que ainda
  # roda entra no meio. O pedido de uma empresa que ela já tinha abandonado não derruba a nova. -> valeu?
  def recusar(account, user, ficha = Onboarding::Montagem::Ficha.new(account))
    account.with_lock do
      next false if ficha.atrasada?

      contado = ficha.contado
      ficha.recusar_empresa
      Onboarding::Empresa::NaMemoria.new(account: account, autor: user).esquecer(contado)
      true
    end
  end

  class Etapas
    # CNPJ tem 14 algarismos. Faltou um ou dois, ainda era um.
    QUASE_UM_CNPJ = 12
    # Ditado algarismo por algarismo.
    PEDACOS_DO_CNPJ = 14
    # O maior pedaço entre os sinais ("01DE"). Palavra maior e sem algarismo ("barra", "traço") não é do número, nem o "/" solto.
    MAIOR_PEDACO_DO_CNPJ = 4
    NAO_DEU = { fala: nil, mudou: false, outra_empresa: false }.freeze

    def initialize(contexto, inputs)
      @account, @user = contexto.values_at(:account, :user)
      @inputs = inputs
      @ficha = Onboarding::Montagem::Ficha.new(@account, recusas: inputs[:recusas])
      @memoria = Onboarding::Empresa::NaMemoria.new(account: @account, autor: @user)
    end

    def empresa
      return contada if @inputs[:conta].present?

      tocada = @ficha.candidatas[@inputs[:candidata].to_i] if @inputs[:candidata]
      return escolher(tocada) if tocada

      ja_sei || descobrir({})
    end

    # Já montada, é a mesma que volta: montar de novo apagaria o que a pessoa corrigiu.
    def montar
      @empresa = @ficha.empresa
      return retrato if @empresa.nil? || @ficha.proposta.present?

      gravar(Onboarding::Montagem::Proposta.new(account: @account, empresa: @empresa).perform)
      retrato
    end

    def corrigir
      @empresa = @ficha.empresa
      antes = Onboarding::Montagem::Atual.de(@account)
      return retrato.merge(NAO_DEU) if antes.nil?

      resultado = Onboarding::Montagem::Proposta.new(account: @account, empresa: @empresa, atual: antes).corrigir(@inputs[:pedido])
      valeu = aplicar(resultado, antes)
      retrato.merge(valeu ? resultado.slice('fala', 'mudou', 'outra_empresa').symbolize_keys : NAO_DEU)
    end

    # O que ela disse na hora de conectar o WhatsApp. Se for sobre o que já está montado, corrige daqui mesmo.
    def conectar
      resposta = Onboarding::Conexao::Pedido.new(
        account: @account, tela: @inputs[:tela], oficial: sim?(:oficial), no_celular: sim?(:no_celular),
        pedido: @inputs[:pedido].to_s.strip.first(Onboarding::Montagem::Proposta::PEDIDO_MAXIMO)
      ).perform
      return resposta unless resposta['ir'] == 'montagem'

      corrigir.merge(ir: 'fica')
    end

    def conectou
      Onboarding::Montagem::HorarioNasCaixas.new(@account).conectou(@inputs[:caixa])
      {}
    end

    def ensaiar
      agente = Onboarding::Montagem::Montador.montado(@account).agente
      perguntas = @ficha.proposta.to_h['perguntas']
      { falas: agente && perguntas ? Onboarding::Montagem::Ensaio.new(agente: agente, perguntas: perguntas).perform : [] }
    end

    private

    def sim?(campo)
      ActiveModel::Type::Boolean.new.cast(@inputs[campo]) == true
    end

    # O que ela já respondeu não se pergunta nem se procura de novo.
    def ja_sei
      return resposta_da_tela(:clara, [@ficha.identidade]) if @ficha.identidade

      resposta_da_tela(:nada, []) if @ficha.recusou?
    end

    def descobrir(resposta)
      resultado = Onboarding::Empresa::Descoberta.new(nome: @account.name, email: @user.email, pessoa: @user.name, resposta: resposta).perform
      lidas = resultado.achadas.map { |achada| achada.to_h.stringify_keys }
      achadas = lidas.map { |lida| com_nome(lida) }
      guardar(achadas.first, lidas.first) if resultado.situacao == :clara
      @ficha.guardar_candidatas(resultado.situacao == :duvida ? achadas : [])
      resposta_da_tela(resultado.situacao, achadas)
    end

    # `lida`: como veio da fonte, antes de emprestar o nome da conta.
    def guardar(empresa, lida = empresa)
      @ficha.guardar_empresa(empresa) { @memoria.anotar(lida) }
    end

    # Empresário individual sem nome fantasia não tem nome para mostrar: vale o da conta.
    def com_nome(empresa)
      empresa.merge('nome' => empresa['nome'].presence || @account.name)
    end

    # A pessoa respondeu com as palavras dela: mandou o CNPJ ou o site, escolheu uma das candidatas ou contou o que faz.
    def contada
      candidatas = @ficha.candidatas
      pelo_cnpj || pelo_site || entre(candidatas) || nao_abriu || so_o_que_contou
    end

    # -> nil quando não é nenhuma delas.
    def entre(candidatas)
      return if candidatas.empty?

      escolhida = Onboarding::Montagem::Escolha.new(account: @account, candidatas: candidatas, resposta: conta).perform
      return if escolhida == :nenhuma
      return escolher(escolhida) if escolhida

      # Sem IA, a pergunta continua, com as mesmas candidatas para tocar.
      @ficha.guardar_candidatas(candidatas)
      resposta_da_tela(:duvida, candidatas)
    end

    def escolher(candidata)
      achada = descobrir(candidata.slice('site', 'cnpj').symbolize_keys)
      return achada if achada[:situacao] == :clara

      guardar(candidata)
      resposta_da_tela(:clara, [candidata])
    end

    def pelo_cnpj
      cnpj = cnpj_da_conta
      return if cnpj.nil?

      achada = descobrir(cnpj: cnpj)
      achada if achada[:situacao] == :clara
    end

    # Ditado, ele vem aos pedaços ("81 403 412 barra 0001 traço 74"), às vezes perto de outro número. O dígito verificador diz
    # qual é ele.
    def cnpj_da_conta
      palavras = conta.split.select { |palavra| com_algarismo?(palavra) || letras(palavra).between?(1, MAIOR_PEDACO_DO_CNPJ) }
      (1..PEDACOS_DO_CNPJ).lazy.flat_map { |pedacos| palavras.each_cons(pedacos).map(&:join) }
                          .filter_map { |trecho| Autonomia::FerramentasProntas::Parametro.cnpj(trecho) }.first
    end

    # O endereço no meio da frase vale mais que a frase: o site diz o resto. A empresa a confirmar só vira pergunta quando
    # a frase não diz o que ela faz.
    def pelo_site
      return if endereco.nil?

      achada = descobrir(site: endereco)
      achada if achada[:situacao] == :clara || (achada[:situacao] == :duvida && !diz_o_que_faz?)
    end

    def endereco
      @endereco ||= conta.split.map { |palavra| palavra.delete_suffix('.') }.find do |palavra|
        palavra.include?('.') && !so_numero?(palavra) && !cnpj_com_letras?(palavra) && Onboarding::Empresa::Site.dominio_de(palavra)
      end
    end

    # O CNPJ ou o endereço que não abriu não diz o que a empresa faz: a pergunta volta, em vez de montar a partir dele.
    def nao_abriu
      o_que = tem_cnpj? ? 'cnpj' : ('site' if endereco)
      return if o_que.nil? || diz_o_que_faz?

      @ficha.guardar_candidatas([])
      resposta_da_tela(:nada, []).merge(nao_abriu: o_que)
    end

    # "Vendo pneu, CNPJ 81..." diz; "meu CNPJ é 81..." não. Só o número ou o endereço, nem precisa perguntar à IA.
    def diz_o_que_faz?
      return false if so_numero?(conta) || (conta.split.one? && (endereco || cnpj_com_letras?(conta)))

      @diz_o_que_faz = Onboarding::Montagem::DizOQueFaz.new(account: @account, resposta: conta).perform if @diz_o_que_faz.nil?
      @diz_o_que_faz
    end

    # Também com um algarismo errado.
    def tem_cnpj?
      return true if cnpj_da_conta || conta.split.any? { |palavra| cnpj_com_letras?(palavra) }

      so_numero?(conta) || Autonomia::Prospecting::Research::Cnpj.digits(conta).length >= QUASE_UM_CNPJ
    end

    # O formato novo: 14 letras ou algarismos, e os dois últimos são algarismos.
    def cnpj_com_letras?(palavra)
      sinais = palavra.upcase.delete("^#{Autonomia::FerramentasProntas::Parametro::ALFANUMERICO}")
      sinais.length == 14 && so_numero?(sinais.last(2))
    end

    # Tem algarismo e nenhuma letra.
    def so_numero?(texto)
      texto.upcase == texto.downcase && com_algarismo?(texto)
    end

    def letras(texto)
      texto.chars.count { |letra| letra.upcase != letra.downcase }
    end

    def com_algarismo?(texto)
      Autonomia::Prospecting::Research::Cnpj.digits(texto).present?
    end

    def so_o_que_contou
      dados = { 'nome' => @account.name, 'conta' => conta }
      @ficha.guardar_empresa(dados) { @memoria.esquecer }
      @ficha.guardar_candidatas([])
      resposta_da_tela(:clara, [dados])
    end

    def conta
      @inputs[:conta].to_s.strip.first(Onboarding::Montagem::Proposta::PEDIDO_MAXIMO)
    end

    def resposta_da_tela(situacao, achadas)
      { situacao: situacao, achadas: achadas.map { |achada| Onboarding::Montagem::Retrato.empresa(achada) } }
    end

    # -> o que a IA entendeu vale? Atrasado, nem "é outra empresa": a tela apagaria a nova.
    def aplicar(resultado, antes)
      return Onboarding::Montagem::NaFila.recusar(@account, @user, @ficha) if resultado['outra_empresa']

      !resultado['mudou'] || gravar(resultado['proposta'], antes: antes)
    end

    # Enquanto a IA pensava, a pessoa pode ter dito que a empresa é outra, ou outra aba pode ter montado ou corrigido: o que
    # chega atrasado não entra. -> gravou?
    def gravar(proposta, antes: nil)
      @account.with_lock do
        next false if @ficha.atrasada?
        next false if @ficha.identidade != @empresa.slice(*Onboarding::Montagem::Ficha::DA_EMPRESA)
        next false if antes ? Onboarding::Montagem::Atual.de(@account) != antes : @ficha.proposta.present?

        Onboarding::Montagem::Montador.new(account: @account, user: @user, empresa: @empresa, proposta: proposta, antes: antes).perform
        Onboarding::Montagem::HorarioNasCaixas.new(@account).trocar(proposta['horario'])
        contado = @ficha.contado
        @ficha.guardar_proposta(proposta)
        @memoria.contou(@ficha.contado, no_lugar_de: contado)
        true
      end
    end

    def retrato
      Onboarding::Montagem::Retrato.new(@account.reload).to_h
    end
  end
end
