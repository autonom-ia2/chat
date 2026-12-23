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
    def initialize(contexto, inputs)
      @account, @user = contexto.values_at(:account, :user)
      @inputs = inputs
      @ficha = Onboarding::Montagem::Ficha.new(@account)
    end

    def empresa
      return contada if @inputs[:conta].present?

      tocada = @ficha.candidatas[@inputs[:candidata].to_i] if @inputs[:candidata]
      tocada ? escolher(tocada) : descobrir({})
    end

    def montar
      @empresa = @ficha.empresa
      gravar(Onboarding::Montagem::Proposta.new(account: @account, empresa: @empresa).perform)
      retrato
    end

    def corrigir
      @empresa = @ficha.empresa
      resultado = Onboarding::Montagem::Proposta.new(account: @account, empresa: @empresa, atual: @ficha.proposta).corrigir(@inputs[:pedido])
      gravar(resultado['proposta']) if resultado['mudou']
      retrato.merge(resultado.slice('fala', 'mudou', 'outra_empresa').symbolize_keys)
    end

    def ensaiar
      agente = Onboarding::Montagem::Montador.montado(@account).agente
      perguntas = @ficha.proposta.to_h['perguntas']
      { falas: agente && perguntas ? Onboarding::Montagem::Ensaio.new(agente: agente, perguntas: perguntas).perform : [] }
    end

    private

    def descobrir(resposta)
      resultado = Onboarding::Empresa::Descoberta.new(nome: @account.name, email: @user.email, pessoa: @user.name, resposta: resposta).perform
      @ficha.guardar_empresa(resultado.achadas.first.to_h) if resultado.situacao == :clara
      @ficha.guardar_candidatas(resultado.situacao == :duvida ? resultado.achadas : [])
      resposta_da_tela(resultado.situacao, resultado.achadas)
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

    # Enquanto a IA pensava, a pessoa pode ter dito que a empresa é outra: a proposta da anterior não entra.
    def gravar(proposta)
      return if Onboarding::Montagem::Ficha.new(@account.reload).identidade != @empresa&.slice(*Onboarding::Montagem::Ficha::DA_EMPRESA)

      Onboarding::Montagem::Montador.new(account: @account, user: @user, empresa: @empresa, proposta: proposta).perform
      @ficha.guardar_proposta(proposta)
    end

    def retrato
      Onboarding::Montagem::Retrato.new(@account.reload).to_h
    end
  end
end
