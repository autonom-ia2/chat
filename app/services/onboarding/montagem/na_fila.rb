# O trabalho do primeiro acesso fora da requisição (#4087, `Crm::Ai::InteractiveOperation`): ler a empresa leva até 10 s
# e a IA pode levar mais, e o rack-timeout de produção corta em 15. A tela pede uma etapa por vez e busca o resultado em
# GET ai_requests/:id.
#
#   empresa   {}, { candidata: posição na lista } ou { conta: 'o que a pessoa respondeu' } => { situacao:, achadas: [...] }
#   montar    {}                                                            => a conta montada (`Montagem::Retrato`)
#   corrigir  { pedido: }                                                   => a conta montada, com `fala`, `mudou` e `outra_empresa`
#   ensaiar   {}                                                            => { falas: [{ pergunta, resposta }] }
module Onboarding::Montagem::NaFila
  OPERACAO = 'primeiros_passos'.freeze
  ETAPAS = %w[empresa montar corrigir ensaiar].freeze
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

  class Etapas
    NAO_DEU = { fala: nil, mudou: false, outra_empresa: false }.freeze

    def initialize(contexto, inputs)
      @account, @user = contexto.values_at(:account, :user)
      @inputs = inputs
      @ficha = Onboarding::Montagem::Ficha.new(@account)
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
      @ficha.recusar_empresa if resultado['outra_empresa']
      resposta = resultado.slice('fala', 'mudou', 'outra_empresa').symbolize_keys
      resposta = NAO_DEU if resposta[:mudou] && !resposta[:outra_empresa] && !gravar(resultado['proposta'], antes: antes)
      retrato.merge(resposta)
    end

    def ensaiar
      agente = Onboarding::Montagem::Montador.montado(@account).agente
      perguntas = @ficha.proposta.to_h['perguntas']
      { falas: agente && perguntas ? Onboarding::Montagem::Ensaio.new(agente: agente, perguntas: perguntas).perform : [] }
    end

    private

    # O que ela já respondeu não se pergunta nem se procura de novo.
    def ja_sei
      return resposta_da_tela(:clara, [@ficha.identidade]) if @ficha.identidade

      resposta_da_tela(:nada, []) if @ficha.recusou?
    end

    def descobrir(resposta)
      resultado = Onboarding::Empresa::Descoberta.new(nome: @account.name, email: @user.email, pessoa: @user.name, resposta: resposta).perform
      achadas = resultado.achadas.map { |achada| com_nome(achada.to_h.stringify_keys) }
      @ficha.guardar_empresa(achadas.first) if resultado.situacao == :clara
      @ficha.guardar_candidatas(resultado.situacao == :duvida ? achadas : [])
      resposta_da_tela(resultado.situacao, achadas)
    end

    # Empresário individual sem nome fantasia não tem nome para mostrar: vale o da conta.
    def com_nome(empresa)
      empresa.merge('nome' => empresa['nome'].presence || @account.name)
    end

    # A pessoa respondeu com as palavras dela: escolheu uma das candidatas, mandou o site ou contou o que a empresa faz.
    def contada
      candidatas = @ficha.candidatas
      if candidatas.any?
        escolhida = Onboarding::Montagem::Escolha.new(account: @account, candidatas: candidatas, resposta: conta).perform
        return resposta_da_tela(:duvida, candidatas) if escolhida.nil?
        return escolher(escolhida) if escolhida != :nenhuma
      end
      pelo_site || so_o_que_contou
    end

    def escolher(candidata)
      achada = descobrir(candidata.slice('site', 'cnpj').symbolize_keys)
      return achada if achada[:situacao] == :clara

      @ficha.guardar_empresa(candidata)
      resposta_da_tela(:clara, [candidata])
    end

    # O endereço no meio da frase vale mais que a frase: o site diz o resto.
    def pelo_site
      endereco = conta.split.find { |palavra| palavra.include?('.') && Onboarding::Empresa::Site.dominio_de(palavra.delete_suffix('.')) }
      return if endereco.nil?

      achada = descobrir(site: endereco.delete_suffix('.'))
      achada if achada[:situacao] == :clara
    end

    def so_o_que_contou
      dados = { 'nome' => @account.name, 'conta' => conta }
      @ficha.guardar_empresa(dados)
      @ficha.guardar_candidatas([])
      resposta_da_tela(:clara, [dados])
    end

    def conta
      @inputs[:conta].to_s.strip.first(Onboarding::Montagem::Proposta::PEDIDO_MAXIMO)
    end

    def resposta_da_tela(situacao, achadas)
      { situacao: situacao, achadas: achadas.map { |achada| Onboarding::Montagem::Retrato.empresa(achada) } }
    end

    # Enquanto a IA pensava, a pessoa pode ter dito que a empresa é outra, ou outra aba pode ter montado ou corrigido: o que
    # chega atrasado não entra. -> gravou?
    def gravar(proposta, antes: nil)
      @account.with_lock do
        next false if @ficha.identidade != @empresa.slice(*Onboarding::Montagem::Ficha::DA_EMPRESA)
        next false if antes ? Onboarding::Montagem::Atual.de(@account) != antes : @ficha.proposta.present?

        Onboarding::Montagem::Montador.new(account: @account, user: @user, empresa: @empresa, proposta: proposta, antes: antes).perform
        @ficha.guardar_proposta(proposta)
        true
      end
    end

    def retrato
      Onboarding::Montagem::Retrato.new(@account.reload).to_h
    end
  end
end
