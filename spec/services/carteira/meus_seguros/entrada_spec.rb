require 'rails_helper'

# A pergunta de "Meus seguros" (#4145): quem abre, e de quem são os seguros que aparecem. Os dados são fictícios.
RSpec.describe Carteira::MeusSeguros::Entrada, :aggregate_failures do
  let(:account) { conta_com_carteira }
  let(:marina) { create(:contact, account: account, name: 'Marina Exemplo') }
  let(:link) { Carteira::LinkDosSeguros.criar!(marina) }

  def entrada = described_class.new(link.reload)

  def conferir(tipo, valor) = entrada.conferir('tipo' => tipo, 'valor' => valor)

  def abre(tipo, valor)
    donos = conferir(tipo, valor)
    entrada.linhas(entrada.seguros(donos)).pluck(:id) if donos
  end

  it 'a pergunta é a mais fácil que a ficha permite, e a segunda fica de saída' do
    expect(entrada.pergunta).to be_nil

    criar_apolice(marina, placa: 'ABC1D23')
    expect(entrada.pergunta).to eq(tipo: 'placa', outra: nil)

    criar_apolice(marina, dono_documento: '10020030088', segurado_nascimento: '1985-03-14')
    expect(entrada.pergunta).to eq(tipo: 'nascimento', outra: 'cpf')
  end

  it 'aceita a placa como a pessoa escreve' do
    carro = criar_apolice(marina, placa: 'ABC1D23')
    expect(abre('placa', 'abc-1d23')).to eq([carro.id])
  end

  it 'no seguro da empresa, pede o CNPJ, e nunca o nascimento de quem dirige' do
    frota = criar_apolice(marina, dono_documento: '11222333000181', segurado_nascimento: '1985-03-14')
    expect(entrada.pergunta).to eq(tipo: 'cnpj', outra: nil)
    expect(abre('nascimento', '1985-03-14')).to be_nil
    expect(abre('cnpj', '1122')).to eq([frota.id])
  end

  it 'aceita o CNPJ com letras' do
    loja = criar_apolice(marina, dono_documento: '12ABC34501DE35')
    expect(abre('cnpj', '12ab')).to eq([loja.id])
  end

  it 'a pessoa da ficha vê também o seguro da empresa dela; quem só sabe o CNPJ vê só o da empresa' do
    carro = criar_apolice(marina, dono_documento: '10020030088')
    loja = criar_apolice(marina, dono_documento: '11222333000181')
    expect(abre('cpf', '1002')).to contain_exactly(carro.id, loja.id)
    expect(abre('cnpj', '1122')).to eq([loja.id])
  end

  it 'pergunta primeiro o que a pessoa da ficha sabe responder' do
    criar_apolice(marina, dono_documento: '40050060007', segurado_nascimento: '1980-01-02')
    criar_apolice(marina, dono_documento: '10020030088')
    Relacionamentos::Documento.where(account_id: account.id).delete_all
    Relacionamentos::Documentos.new(account).guardar(marina, '10020030088')
    expect(entrada.pergunta).to eq(tipo: 'cpf', outra: 'nascimento')
  end

  it 'o dado que duas pessoas da ficha têm igual não abre os seguros de nenhuma' do
    criar_apolice(marina, dono_documento: '10020030088', segurado_nascimento: '1985-03-14')
    criar_apolice(marina, dono_documento: '40050060007', segurado_nascimento: '1985-03-14')
    expect(entrada.pergunta).to eq(tipo: 'cpf', outra: nil)
    expect(abre('nascimento', '1985-03-14')).to be_nil
  end

  it 'ficha de duas pessoas: cada uma vê só os seus' do
    dela = criar_apolice(marina, dono_documento: '10020030088', segurado_nascimento: '1985-03-14')
    dele = criar_apolice(marina, dono_documento: '40050060007', segurado_nascimento: '1980-01-02')

    expect(abre('nascimento', '1985-03-14')).to eq([dela.id])
    expect(abre('cpf', '4005')).to eq([dele.id])
  end

  it 'o seguro sem documento é da pessoa da ficha; sem saber quem ela é, só abre com um dado dele' do
    dela = criar_apolice(marina, dono_documento: '10020030088')
    criar_apolice(marina, dono_documento: '40050060007')
    sem_dono = criar_apolice(marina, placa: 'ABC1D23')
    # O documento da ficha pode ter nascido do seguro: aqui interessa a ficha sem nenhum.
    Relacionamentos::Documento.where(account_id: account.id).delete_all
    expect(abre('cpf', '1002')).to eq([dela.id])
    expect(abre('placa', 'ABC1D23')).to eq([sem_dono.id])

    Relacionamentos::Documentos.new(account).guardar(marina, '10020030088')
    expect(abre('cpf', '1002')).to contain_exactly(dela.id, sem_dono.id)
  end

  it 'errar não conta nada, para depois de cinco e volta em uma hora' do
    criar_apolice(marina, dono_documento: '10020030088')
    antes = entrada.pergunta

    described_class::ERROS_SEGUIDOS.times { expect(conferir('cpf', '9999')).to be_nil }
    expect(entrada.pergunta).to eq(antes)
    expect(entrada.pausa?).to be(true)
    expect(conferir('cpf', '1002')).to be_nil

    travel_to(described_class::ESPERA.from_now + 1.minute) { expect(conferir('cpf', '1002')).to be_present }
  end

  it 'quem insiste em adivinhar acaba com um link vencido' do
    criar_apolice(marina, dono_documento: '10020030088')
    link.update!(erros_no_total: described_class::ERROS_DO_LINK - 1)

    conferir('cpf', '9999')
    expect(link.reload.vale?).to be(false)
  end

  it 'a marca de um aparelho não serve em outro link' do
    criar_apolice(marina, dono_documento: '10020030088')
    donos = conferir('cpf', '1002')
    expect(described_class.new(Carteira::LinkDosSeguros.criar!(marina)).seguros(donos)).to be_nil
  end
end
