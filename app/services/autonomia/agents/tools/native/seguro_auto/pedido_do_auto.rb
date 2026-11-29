# O PEDIDO DA COTAÇÃO do Seguro Auto Justos (#3273, T12): lê os parâmetros de `cotar_seguro_auto` como o modelo mandou
# e confere a forma de cada um, SEM IO. Quem consulta a Justos (veículo, CPF, seguradoras) é a `SeguroAuto::Cotacao`.
#
# Ordem (plano T12, passo 2): primeiro o perfil (`perfil`): o `fora_do_perfil` que o cliente contou é conferido contra
# o enum ANTES de qualquer coisa (valor fora da lista = dado fora do formato, nunca chega à nota; T10 correção 2) e o
# carro modificado também é fora do perfil, sem chamar a Justos (R-P24). Depois o que falta (`faltando`): placa ou
# chassi (e a forma de cada um que veio, `IdentificadorDoVeiculo`, T12 correção 2), CPF com 11 dígitos, CEP com 8,
# `ja_tem_seguro` booleano e a forma dos opcionais que vieram. Texto vazio ("") vale como ausente: o modelo manda null
# quando não sabe, e nunca inventa (T16 correção 1). Placa ou chassi fora da forma só falta quando o outro também não
# serve: com um que serve, a consulta vai por ele e o fora da forma vale como "" (requisito do T12 aprovado, no T13).
#
# Nada aqui interpreta o que o cliente escreveu: o modelo preenche campos estruturados (enum, inteiro, booleano) e o
# servidor só confere contra a lista. Dígitos com `delete('^0-9')`, sem regex.
class Autonomia::Agents::Tools::Native::SeguroAuto::PedidoDoAuto
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto

  # Os motivos de fora do perfil que o cliente conta (o enum do parâmetro); todos têm frase na nota
  # (`FalhasDoAuto::MOTIVOS_DO_PERFIL`).
  PERFIS = %w[aplicativo taxi eletrico blindado gnv pep].freeze
  # O `relationship` do `main_driver` na documentação v2 da Justos.
  PARENTESCOS = %w[spouse parent child sibling employee business_partner other].freeze
  SIM = [true, 'true'].freeze
  NAO = [false, 'false'].freeze
  CPF_DIGITOS = 11
  CEP_DIGITOS = 8
  CLASSES_DE_BONUS = (0..10)
  CAMPOS_DIGITADOS = %w[nome data_nascimento sexo].freeze
  TEXTO_DO_PERFIL = 'Este carro ou este uso está fora do perfil da Justos. Diga ao cliente em uma frase que a Justos não ' \
                    'oferece este seguro para esse caso e passe a conversa para a equipe. A nota para a equipe já foi ' \
                    'deixada.'.freeze
  TEXTO_DOS_DADOS = 'Para cotar ainda falta, ou veio fora do formato: %<campos>s. Peça ao cliente só isso, sem repetir o ' \
                    'que ele já disse, e chame de novo com tudo o que já tem. Dado que o cliente não deu vai como null, ' \
                    'nunca inventado.'.freeze
  TEXTO_DA_PLACA = ' A placa veio fora do formato: peça ao cliente para conferir a placa ou mandar o chassi, que está ' \
                   'no documento do carro.'.freeze

  def initialize(params)
    @params = params.to_h
  end

  # -> nil ou a `Falta` do perfil: `dados_da_cotacao_auto` (o `fora_do_perfil` fora do enum) ou `fora_do_perfil`, com o
  # motivo em `extra['motivo']` para a nota da equipe.
  def perfil
    motivo = texto('fora_do_perfil')
    return falta_dos_dados(%w[fora_do_perfil]) if motivo && PERFIS.exclude?(motivo)
    return fora_do_perfil(motivo) if motivo

    fora_do_perfil('modificado') if SIM.include?(@params['modificado'])
  end

  # -> os nomes de parâmetro que faltam ou vieram fora do formato, na ordem em que o cliente os daria.
  def faltando
    [*falta_do_veiculo, *falta_da_pessoa, *falta_da_apolice, *falta_do_condutor]
  end

  # Placa ou chassi que dá para consultar: algum veio e nenhum dos que vieram está fora da forma.
  def veiculo?
    falta_do_veiculo.empty?
  end

  def falta_dos_dados(campos = faltando)
    lista = campos.map { |campo| "`#{campo}`" }.join(', ')
    texto = format(TEXTO_DOS_DADOS, campos: lista)
    texto += TEXTO_DA_PLACA if campos.include?('placa') && placa_crua.present?
    SeguroAuto::Falta.new(codigo: 'dados_da_cotacao_auto', texto: texto, faltando: campos)
  end

  # O identificador que vai à consulta: o que veio, menos o fora da forma quando o outro serve ("").
  def placa = placa_serve? || !chassi_serve? ? placa_crua : ''
  def chassi = chassi_serve? || !placa_serve? ? chassi_cru : ''
  def cpf = digitos('cpf')
  def cep_pernoite = digitos('cep_pernoite')
  # Sem o CEP de residência vale o do pernoite (plano T12).
  def cep_residencia = digitos('cep_residencia').presence || cep_pernoite
  def ja_tem_seguro? = SIM.include?(@params['ja_tem_seguro'])
  def classe_de_bonus = inteiro(@params['classe_de_bonus'])
  def codigo_da_seguradora = inteiro(@params['seguradora_anterior_codigo'])
  def versao_fipe = @params['versao_fipe']
  def zero_km = @params['zero_km']
  def leilao? = SIM.include?(@params['leilao'])
  def menor_de_24_contado? = SIM.include?(@params['alguem_menor_de_24_dirige'])
  def codigo_ci = texto('codigo_ci')
  def manter_plano = texto('manter_plano')
  # O plano pronto pedido pelo nome já na primeira cotação (cru: quem confere se a cotação o tem é a `Cotacao`).
  def plano = texto('plano')
  def coberturas = @params['coberturas'].is_a?(Hash) ? @params['coberturas'].compact : {}

  # Renovação = já tem seguro e deu algum dado da apólice (a classe de bônus ou a seguradora): então exige os dois.
  def renovacao?
    ja_tem_seguro? && (!classe_de_bonus.nil? || !codigo_da_seguradora.nil?)
  end

  # Já tem seguro, mas não deu nada da apólice: cota como seguro novo e avisa (plano T12, passo 5).
  def sem_apolice?
    ja_tem_seguro? && !renovacao?
  end

  # Nome, nascimento e sexo do SEGURADO, só quando a ferramenta pediu (o que a Justos achou pelo CPF vence).
  def digitados
    CAMPOS_DIGITADOS.index_with { |campo| texto(campo) }
  end

  # O condutor principal, quando outra pessoa dirige mais: nil sem nenhum dado dele.
  def condutor
    dados = @params['condutor_principal']
    return unless dados.is_a?(Hash) && dados.values.any?(&:present?)

    { 'cpf' => dados['cpf'].to_s.delete('^0-9'), 'parentesco' => dados['parentesco'].to_s.strip.presence,
      'digitados' => CAMPOS_DIGITADOS.index_with { |campo| dados[campo].to_s.strip.presence } }
  end

  # E-mail, telefone e início da vigência, guardados para a proposta (não perguntar de novo); o T14 confere a forma.
  def contato
    { 'email' => texto('email'), 'telefone' => texto('telefone'), 'inicio_vigencia' => texto('inicio_vigencia') }
  end

  # O pedido já conferido, para a chave de idempotência (`Chaves.do_pedido`): o que muda a cotação. O contato fica de
  # fora (não muda o preço). `manter_plano` e `plano` entram pela chave, como vieram: a repetição idêntica acha a
  # cotação feita (e `plano` é a base do personalizado, que muda o preço).
  def canonico
    { 'placa' => placa, 'chassi' => chassi, 'cpf' => cpf, 'cep_pernoite' => cep_pernoite, 'cep_residencia' => cep_residencia,
      'ja_tem_seguro' => ja_tem_seguro?, 'classe_de_bonus' => classe_de_bonus, 'seguradora' => codigo_da_seguradora,
      'codigo_ci' => codigo_ci, 'versao_fipe' => inteiro(versao_fipe), 'zero_km' => booleano(zero_km), 'leilao' => leilao?,
      'menor_de_24' => menor_de_24_contado?, 'condutor' => condutor, 'digitados' => digitados,
      'coberturas' => coberturas, 'manter_plano' => manter_plano, 'plano' => plano }
  end

  private

  # Nada veio: placa. Um que serve: nada falta. Nenhum serve: os que vieram fora da forma.
  def falta_do_veiculo
    return %w[placa] if placa_crua.empty? && chassi_cru.empty?
    return [] if placa_serve? || chassi_serve?

    [('placa' if placa_crua.present?), ('chassi' if chassi_cru.present?)].compact
  end

  def placa_crua = SeguroAuto::VeiculoDoAuto.so_letras_e_digitos(@params['placa'])
  def chassi_cru = SeguroAuto::VeiculoDoAuto.so_letras_e_digitos(@params['chassi'])
  def placa_serve? = SeguroAuto::IdentificadorDoVeiculo.placa?(placa_crua)
  def chassi_serve? = SeguroAuto::IdentificadorDoVeiculo.chassi?(chassi_cru)

  def falta_da_pessoa
    lista = []
    lista << 'cpf' unless cpf.length == CPF_DIGITOS
    lista << 'cep_pernoite' unless cep_pernoite.length == CEP_DIGITOS
    lista << 'cep_residencia' if digitos('cep_residencia').present? && digitos('cep_residencia').length != CEP_DIGITOS
    lista << 'ja_tem_seguro' if booleano(@params['ja_tem_seguro']).nil?
    lista
  end

  # A forma dos dados da apólice que vieram.
  def falta_da_apolice
    lista = []
    lista << 'classe_de_bonus' if classe_faltando?
    lista << 'seguradora_anterior_codigo' if presente?('seguradora_anterior_codigo') && codigo_da_seguradora.nil?
    lista
  end

  # A classe veio fora de 0 a 10; ou não veio e a renovação a exige (já tem seguro e veio a seguradora).
  def classe_faltando?
    return !CLASSES_DE_BONUS.cover?(classe_de_bonus) if presente?('classe_de_bonus')

    ja_tem_seguro? && !codigo_da_seguradora.nil?
  end

  def falta_do_condutor
    dados = condutor
    return [] if dados.nil?

    lista = []
    lista << 'condutor_principal.cpf' unless dados['cpf'].length == CPF_DIGITOS
    lista << 'condutor_principal.parentesco' unless PARENTESCOS.include?(dados['parentesco'])
    lista
  end

  def fora_do_perfil(motivo)
    SeguroAuto::Falta.new(codigo: 'fora_do_perfil', texto: TEXTO_DO_PERFIL, extra: { 'motivo' => motivo })
  end

  def presente?(nome)
    @params[nome].to_s.strip.present?
  end

  def texto(nome)
    @params[nome].to_s.strip.presence
  end

  def digitos(nome)
    @params[nome].to_s.delete('^0-9')
  end

  def inteiro(valor)
    Integer(valor.to_s.strip, 10, exception: false)
  end

  def booleano(valor)
    return true if SIM.include?(valor)

    false if NAO.include?(valor)
  end
end
