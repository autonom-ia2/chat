# Quem é a empresa que acabou de criar a conta (#4087, termos 5.1 a 5.3). Com o nome da conta e o e-mail do cadastro,
# devolve o que ela é, para o Guia chegar sabendo, ou o que perguntar.
#
# Ordem, em até 10 segundos: o domínio do e-mail (`PeloDominio`); sem domínio próprio, o nome (`PeloNome`), que só usa a
# busca paga com `paga: true`.
#
# `situacao`:
#   - `clara`: um sinal da própria pessoa confirma (o e-mail é do domínio da empresa, ela é sócia, ou ela mesma mandou o
#     site ou o CNPJ). O Guia segue sem perguntar.
#   - `duvida`: há de 1 a 3 candidatas e nenhum sinal que decida. Uma pergunta só, com elas.
#   - `nada`: o Guia pergunta o que a empresa faz.
#
# Nunca levanta e nunca grava: falhou, é `nada`, e a conversa segue. O log leva só situação, fontes e tempo.
class Onboarding::Empresa::Descoberta
  Achada = Onboarding::Empresa::Achada
  Cadastro = Onboarding::Empresa::Cadastro
  Nome = Onboarding::Empresa::Nome
  Site = Onboarding::Empresa::Site

  TEMPO_TOTAL = 10
  # Domínio que é do provedor, não da empresa.
  DE_TODO_MUNDO = (EmailConexao::Provedores::LISTA.values.flat_map { |provedor| Array(provedor[:dominios]) } +
                   %w[uol.com.br bol.com.br terra.com.br ig.com.br globo.com globomail.com r7.com oi.com.br zipmail.com.br
                      proton.me protonmail.com aol.com gmx.com zoho.com]).uniq.freeze

  # O endereço é da rede, não da empresa: o perfil dela não se lê sem entrar.
  DE_REDE_SOCIAL = %w[instagram.com facebook.com fb.com tiktok.com youtube.com linkedin.com twitter.com x.com linktr.ee
                      wa.me whatsapp.com].freeze

  Resultado = Struct.new(:situacao, :achadas, :fontes, :tempo_ms, keyword_init: true)

  # `resposta`: o que a pessoa mandou ao responder a pergunta, `{ site: }` ou `{ cnpj: }`.
  def initialize(nome:, email:, pessoa: nil, resposta: {}, paga: false)
    @dominio_do_email = email.to_s.downcase.strip.split('@').last.to_s
    @pessoa = pessoa
    @nome = nome_da_empresa(nome)
    @resposta = resposta
    @paga = paga
    @fontes = []
  end

  def perform
    @prazo = Onboarding::Empresa::Prazo.new(TEMPO_TOTAL)
    situacao, achadas = pelo_cnpj || pelo_dominio || pelo_nome || :nada
    achadas = Array(achadas)
    achadas = achadas.map(&:candidata) if situacao == :duvida
    registrar(Resultado.new(situacao: situacao, achadas: achadas, fontes: @fontes.uniq, tempo_ms: @prazo.gasto_ms))
  rescue StandardError => e
    ChatwootExceptionTracker.new(e).capture_exception
    Resultado.new(situacao: :nada, achadas: [], fontes: @fontes.uniq, tempo_ms: @prazo.gasto_ms)
  end

  private

  # O cadastro sem empresa grava o nome da pessoa ou o domínio do e-mail no lugar: isso não é o nome da empresa.
  def nome_da_empresa(nome)
    return if nome.blank? || nome.casecmp?(@dominio_do_email)
    return if @pessoa.present? && Nome.junto(nome) == Nome.junto(@pessoa)

    nome.squish
  end

  def pelo_cnpj
    cnpj = Autonomia::FerramentasProntas::Parametro.cnpj(@resposta[:cnpj])
    cadastro = Cadastro.ativos([cnpj], @prazo).first if cnpj
    return if cadastro.nil?

    @fontes << 'cnpj'
    # O nome da conta só vale se for o desta empresa; senão, o do cadastro.
    [:clara, [Achada.de(nome: (@nome if @nome && cadastro.bate?(@nome)), cadastro: cadastro)]]
  end

  def pelo_dominio
    informado = Site.dominio_de(@resposta[:site])
    # Mandou o CNPJ e ele não abriu: o e-mail pode ser de outra empresa dela.
    dominio = informado || (Site.dominio_de(@dominio_do_email) if @resposta[:cnpj].blank?)
    return if dominio.nil? || (DE_TODO_MUNDO + DE_REDE_SOCIAL).include?(dominio)

    procurar(Onboarding::Empresa::PeloDominio.new(dominio, nome: @nome, pessoa: @pessoa, prazo: @prazo, informado: informado.present?))
  end

  # Ela mandou o CNPJ ou o site e ele não abriu: o nome da conta pode ser de outra empresa dela.
  def pelo_nome
    return if @nome.nil? || @resposta.values_at(:cnpj, :site).any?(&:present?)

    procurar(Onboarding::Empresa::PeloNome.new(@nome, pessoa: @pessoa, prazo: @prazo, paga: @paga))
  end

  def procurar(busca)
    busca.procurar
  ensure
    @fontes.concat(busca.fontes)
  end

  def registrar(resultado)
    Rails.logger.info("[onboarding][empresa] situacao=#{resultado.situacao} fontes=#{resultado.fontes.join(',')} " \
                      "achadas=#{resultado.achadas.size} ms=#{resultado.tempo_ms}")
    resultado
  end
end
