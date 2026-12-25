# O que a descoberta achou, anotado onde o Guia lembra da empresa (#4087): a pessoa vê, corrige e apaga em "O que o Guia
# anotou". O que ela corrigiu não é sobrescrito (`Autonomia::Guide::PerfilDaEmpresa`).
#
# A empresa vem em hash de texto, com os campos de `Achada`. O que foi lido do site leva a fonte `site`, inclusive o CNPJ
# escrito nele; o que veio do cadastro leva a fonte `cnpj`. Assim, trocar um deles tira só o que veio dele.
class Onboarding::Empresa::NaMemoria
  IDENTIDADE = %w[cnpj site].freeze

  def initialize(account:, autor:)
    @account = account
    @perfil = Autonomia::Guide::PerfilDaEmpresa.new(account: account, autor: autor)
  end

  # Empresa nova: o que se sabia da anterior por fonte pública sai antes.
  def anotar(empresa)
    esquecer
    if empresa['site'].present?
      gravar('site', empresa['site'], :site)
    else
      gravar('cnpj', cnpj_de(empresa), :cnpj)
    end
    completar(empresa)
  end

  # O que se lê a partir do CNPJ ou do site que já está anotado. Se a pessoa trocou ou apagou esse, nada entra.
  def completar(empresa)
    do_site(empresa) if empresa['site'].present?
    do_cadastro(empresa) if empresa['cnpj'].present?
  end

  # O que a empresa é, para quem contou com as próprias palavras. Na correção da montagem, `no_lugar_de` é o ramo de antes:
  # se ela já mudou ou apagou a anotação à mão, vale o que ela fez.
  def contou(ramo, no_lugar_de: nil)
    return if ramo == no_lugar_de

    # Com a linha travada: o que ela mudar à mão agora espera, e fica por cima.
    Autonomia::Guide::Memoria.transaction do
      gravar('o_que_vende', ramo, :pessoa) if como_o_guia_deixou?(no_lugar_de)
    end
  end

  # "Não é a minha empresa": sai o que veio de fonte pública, o CNPJ e o site mesmo corrigidos por ela, e o ramo que ela
  # tinha contado (`contado`). O resto que ela corrigiu fica.
  def esquecer(contado = nil)
    # O CNPJ e o site primeiro: a leitura que ainda grava confere um deles antes de cada fato, e sem ele não grava mais.
    fatos.where(chave: IDENTIDADE).or(do_ramo(contado)).delete_all
    @perfil.esquecer_publicos
  end

  private

  def fatos
    Autonomia::Guide::Memoria.fatos_da_empresa(@account)
  end

  # Sem ramo antes, o Guia não tinha anotado nada por ela: o que tiver a fonte `pessoa` ela escreveu à mão.
  def como_o_guia_deixou?(ramo)
    atual = fatos.lock.find_by(chave: 'o_que_vende')
    ramo.blank? ? atual&.fonte != 'pessoa' : atual&.texto == guardado(ramo)
  end

  def do_ramo(ramo)
    fatos.where(chave: 'o_que_vende', texto: guardado(ramo))
  end

  # Como o `PerfilDaEmpresa` guarda o texto.
  def guardado(texto)
    texto.to_s.delete('[]').squish.truncate(Autonomia::Guide::Memoria::TAMANHO, separator: ' ')
  end

  def do_site(empresa)
    site = empresa['site']
    gravar('cnpj', cnpj_de(empresa), :site, lido_de: site)
    gravar('nome_fantasia', empresa['nome'], :site, lido_de: site) if empresa['cnpj'].blank?
    gravar('o_que_vende', empresa['descricao'], :site, lido_de: site)
  end

  def do_cadastro(empresa)
    cnpj = empresa['cnpj']
    gravar('nome_fantasia', empresa['nome'], :cnpj, lido_de: cnpj)
    gravar('atividade', empresa['atividade'], :cnpj, lido_de: cnpj)
    gravar('cidade', empresa.values_at('cidade', 'uf').compact_blank.join(', '), :cnpj, lido_de: cnpj)
  end

  def gravar(chave, valor, fonte, lido_de: nil)
    @perfil.gravar(chave, valor, fonte: fonte, lido_de: lido_de)
  end

  def cnpj_de(empresa)
    empresa['cnpj'] && Autonomia::FerramentasProntas::Fontes::Cnpj.formatado(empresa['cnpj'])
  end
end
