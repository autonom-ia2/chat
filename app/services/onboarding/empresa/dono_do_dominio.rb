# O CNPJ de quem registrou um domínio .br (#4087), no serviço público e grátis do Registro.br. Vale até quando o site não
# abre para o servidor. O dono pode ser a agência que fez o site: quem chama confere antes de usar.
# Só o CNPJ sai daqui: o nome do responsável e o CPF de quem registrou como pessoa são ignorados.
module Onboarding::Empresa::DonoDoDominio
  ClienteHttp = Autonomia::FerramentasProntas::ClienteHttp
  HOST = 'rdap.registro.br'.freeze
  FIM = '.br'.freeze
  TITULAR = 'registrant'.freeze

  module_function

  def cnpj(dominio, segundos)
    return unless dominio.end_with?(FIM)

    cliente = ClienteHttp.new(hosts: [HOST], prazo_final: ClienteHttp.agora + segundos)
    # Esta leitura do cliente é a que aceita o tipo `application/rdap+json`.
    dados = cliente.get_json_vazio_e_nao_encontrado(HOST, "/domain/#{dominio}", prazo: segundos)
    titular = Array(dados['entities']).find { |entidade| Array(entidade['roles']).include?(TITULAR) }
    documento = Array(titular&.dig('publicIds')).find { |id| id['type'] == 'cnpj' }
    Autonomia::Prospecting::Research::Cnpj.normalize(documento && documento['identifier'])
  end
end
