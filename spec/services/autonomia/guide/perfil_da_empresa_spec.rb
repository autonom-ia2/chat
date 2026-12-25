require 'rails_helper'

# O que o Guia sabe da empresa sem ninguém ensinar (#4082): quem escreve por cima de quem, e o que chega ao modelo.
RSpec.describe Autonomia::Guide::PerfilDaEmpresa do
  let(:conta) { create(:account) }
  let(:admin) { create(:user, account: conta, role: :administrator) }
  let(:memorias) { Autonomia::Guide::Memoria }
  let(:perfil) { described_class.new(account: conta, autor: admin) }

  it 'grava o fato com a fonte e a data', :aggregate_failures do
    fato = perfil.gravar(:cidade, '  Campinas],   SP ', fonte: :cnpj)

    expect(fato).to have_attributes(chave: 'cidade', texto: 'Campinas, SP', fonte: 'cnpj', user_id: nil)
    expect(fato.conferida_em).to be_within(1.minute).of(Time.current)
  end

  # A lista aberta se atualiza sozinha. O sinal vai só no canal de quem pediu a leitura, sem o que foi anotado.
  it 'cada fato novo de fonte pública avisa a tela de quem pediu a leitura' do
    expect { perfil.gravar(:cidade, 'Campinas', fonte: :cnpj) }
      .to have_enqueued_job(ActionCableBroadcastJob)
      .with([admin.pubsub_token], 'guide.memoria.updated', { account_id: conta.id }).once
  end

  it 'o que a pessoa disse, ou o fato que continua igual, não avisa', :aggregate_failures do
    perfil.gravar(:cidade, 'Campinas', fonte: :cnpj)

    expect { perfil.gravar(:cidade, 'Campinas', fonte: :cnpj) }.not_to have_enqueued_job(ActionCableBroadcastJob)
    expect { perfil.gravar(:cidade, 'Jundiaí', fonte: 'pessoa') }.not_to have_enqueued_job(ActionCableBroadcastJob)
  end

  it 'a fonte pública atualiza o que veio de fonte pública, sem repetir a chave', :aggregate_failures do
    perfil.gravar(:cidade, 'Campinas', fonte: :cnpj)
    perfil.gravar(:cidade, 'Valinhos', fonte: :site)

    expect(memorias.fatos_da_empresa(conta).pluck(:texto, :fonte)).to eq([%w[Valinhos site]])
  end

  it 'nunca escreve por cima do que a pessoa corrigiu', :aggregate_failures do
    fato = perfil.gravar(:cidade, 'Campinas', fonte: :cnpj)
    fato.corrigir('Jundiaí', autor: admin)

    expect(perfil.gravar(:cidade, 'Campinas', fonte: :site)).to be_nil
    expect(fato.reload).to have_attributes(texto: 'Jundiaí', fonte: 'pessoa')
  end

  it 'a resposta da pessoa vale sempre, inclusive por cima da anterior dela', :aggregate_failures do
    perfil.gravar(:atividade, 'Padaria', fonte: :cnpj)
    perfil.gravar(:atividade, 'Confeitaria', fonte: 'pessoa')
    fato = perfil.gravar(:atividade, 'Bolos por encomenda', fonte: 'pessoa')

    expect(fato.reload).to have_attributes(texto: 'Bolos por encomenda', fonte: 'pessoa', conferida_em: nil)
    expect(perfil.gravar(:atividade, 'Padaria', fonte: :site)).to be_nil
  end

  it 'esquece o que veio de fonte pública e mantém o que a pessoa disse, só nesta conta', :aggregate_failures do
    outra = create(:account)
    described_class.new(account: outra, autor: admin).gravar(:cidade, 'Santos', fonte: :cnpj)
    memorias.create!(account: conta, texto: 'Sábado não abre', autor_id: admin.id)
    perfil.gravar(:cnpj, '00.000.000/0001-91', fonte: :cnpj)
    perfil.gravar(:cidade, 'Campinas', fonte: :site)
    perfil.gravar(:atividade, 'Padaria', fonte: 'pessoa')

    expect(perfil.esquecer_publicos).to eq(2)
    expect(memorias.da_corretora(conta).pluck(:texto)).to contain_exactly('Sábado não abre', 'Padaria')
    expect(memorias.fatos_da_empresa(outra).count).to eq(1)
  end

  it 'conferir de novo atualiza o que existe e não traz de volta o que foi apagado', :aggregate_failures do
    perfil.gravar(:cidade, 'Campinas', fonte: :cnpj)
    perfil.gravar(:atividade, 'Padaria', fonte: :cnpj).destroy!

    expect(perfil.gravar(:cidade, 'Valinhos', fonte: :cnpj, so_atualizar: true).texto).to eq('Valinhos')
    expect(perfil.gravar(:atividade, 'Padaria', fonte: :cnpj, so_atualizar: true)).to be_nil
    expect(memorias.fatos_da_empresa(conta).pluck(:chave)).to eq(['cidade'])
  end

  it 'valor vazio não vira fato, e o comprido é cortado na palavra', :aggregate_failures do
    expect(perfil.gravar(:site, ' ', fonte: :site)).to be_nil
    expect(perfil.gravar(:o_que_vende, 'seguro de vida ' * 30, fonte: :site).texto.length).to be <= 200
  end

  it 'chave ou fonte fora da lista é erro de quem chama', :aggregate_failures do
    expect { perfil.gravar(:telefone, '11 99999', fonte: :site) }.to raise_error(ActiveRecord::RecordInvalid)
    expect { perfil.gravar(:cidade, 'Campinas', fonte: :anexo) }.to raise_error(ActiveRecord::RecordInvalid)
  end

  it 'outra descoberta gravou primeiro: fica a dela, sem erro' do
    relacao = memorias.where(account: conta, user_id: nil).where.not(chave: nil)
    allow(relacao).to receive(:find_or_initialize_by).and_return(memorias.new(account: conta, chave: 'cidade'))
    allow(memorias).to receive(:fatos_da_empresa).and_return(relacao)
    memorias.create!(account: conta, chave: 'cidade', texto: 'Valinhos', fonte: 'cnpj', autor_id: admin.id)

    expect(perfil.gravar(:cidade, 'Campinas', fonte: :cnpj)).to be_nil
  end

  it 'a resposta da pessoa entra mesmo quando a descoberta gravou primeiro' do
    relacao = memorias.where(account: conta, user_id: nil).where.not(chave: nil)
    gravado = memorias.create!(account: conta, chave: 'cidade', texto: 'Valinhos', fonte: 'cnpj', autor_id: admin.id)
    allow(relacao).to receive(:find_or_initialize_by).and_return(memorias.new(account: conta, chave: 'cidade'), gravado)
    allow(memorias).to receive(:fatos_da_empresa).and_return(relacao)

    expect(perfil.gravar(:cidade, 'Campinas', fonte: 'pessoa')).to have_attributes(id: gravado.id, texto: 'Campinas', fonte: 'pessoa')
  end

  it 'o que foi lido do CNPJ antigo não entra depois da troca', :aggregate_failures do
    cnpj = perfil.gravar(:cnpj, '12.345.678/0001-90', fonte: :cnpj)
    expect(perfil.gravar(:cidade, 'Campinas', fonte: :cnpj, lido_de: '12345678000190')).to be_present

    cnpj.corrigir('98.765.432/0001-98', autor: admin)
    expect(perfil.gravar(:cidade, 'Campinas', fonte: :cnpj, lido_de: '12345678000190')).to be_nil
    expect(memorias.fatos_da_empresa(conta).pluck(:chave)).to eq(['cnpj'])
  end

  it 'o site que veio do CNPJ antigo sai com o que foi lido dele, e não traz mais nada', :aggregate_failures do
    cnpj = perfil.gravar(:cnpj, '12.345.678/0001-90', fonte: :cnpj, lido_de: '12345678000190')
    perfil.gravar(:site, 'antiga.com.br', fonte: :cnpj, lido_de: '12345678000190')
    perfil.gravar(:publico, 'Famílias', fonte: :site, lido_de: 'antiga.com.br')
    cnpj.corrigir('98.765.432/0001-98', autor: admin)

    expect(perfil.gravar(:o_que_vende, 'Bolos', fonte: :site, lido_de: 'antiga.com.br')).to be_nil
    expect(memorias.fatos_da_empresa(conta).pluck(:chave)).to eq(['cnpj'])
  end

  it 'errar um número do CNPJ não apaga nada; o CNPJ certo troca, e escrever que não tem também', :aggregate_failures do
    cnpj = perfil.gravar(:cnpj, '12.345.678/0001-95', fonte: :cnpj)
    perfil.gravar(:cidade, 'Campinas', fonte: :cnpj)
    chaves = -> { memorias.fatos_da_empresa(conta).pluck(:chave) }

    expect { cnpj.corrigir('98.765.432/0001-89', autor: admin) }.not_to have_enqueued_job(Onboarding::RelerEmpresaJob)
    expect(chaves.call).to contain_exactly('cnpj', 'cidade')
    expect { cnpj.corrigir('98.765.432/0001-98', autor: admin) }.to have_enqueued_job(Onboarding::RelerEmpresaJob)
    expect(chaves.call).to eq(['cnpj'])

    perfil.gravar(:cidade, 'Santos', fonte: :cnpj)
    cnpj.corrigir('Não temos', autor: admin)
    expect(chaves.call).to eq(['cnpj'])
  end

  it 'o mesmo CNPJ com e sem pontuação não é troca de empresa', :aggregate_failures do
    cnpj = perfil.gravar(:cnpj, '12345678000190', fonte: :cnpj)
    perfil.gravar(:cidade, 'Campinas', fonte: :cnpj, lido_de: '12345678000190')

    cnpj.corrigir('12.345.678/0001-90', autor: admin)
    expect(memorias.fatos_da_empresa(conta).pluck(:chave)).to contain_exactly('cnpj', 'cidade')
    cnpj.corrigir('12345678000190', autor: admin)
    expect(memorias.fatos_da_empresa(conta).pluck(:chave)).to contain_exactly('cnpj', 'cidade')
  end

  it 'trocar o site tira o que veio do antigo, e o mesmo site escrito de outro jeito não', :aggregate_failures do
    site = perfil.gravar(:site, 'https://www.minha-empresa.com.br/', fonte: :site)
    perfil.gravar(:o_que_vende, 'Bolos', fonte: :site)

    site.corrigir('minha-empresa.com.br', autor: admin)
    expect(memorias.fatos_da_empresa(conta).count).to eq(2)
    perfil.gravar(:site, 'minhaempresa.com.br', fonte: 'pessoa')
    expect(memorias.fatos_da_empresa(conta).pluck(:chave)).to eq(['site'])
  end

  it 'chega ao modelo com o nome do fato, na ordem da lista, antes das anotações' do
    perfil.gravar(:cidade, 'Campinas', fonte: :cnpj)
    perfil.gravar(:nome_fantasia, 'Padaria Sol', fonte: :site)
    memorias.create!(account: conta, texto: 'Sábado não abre', autor_id: admin.id)
    bloco = memorias.bloco(conta, admin)

    posicoes = ['Nome: Padaria Sol', 'Cidade: Campinas', 'Sobre a empresa:', 'Sábado não abre'].map { |trecho| bloco.index(trecho) }

    expect(posicoes).to all(be_present).and eq(posicoes.sort_by(&:to_i))
  end

  it 'só o fato que ninguém corrigiu vai marcado como de fonte pública', :aggregate_failures do
    fato = perfil.gravar(:cidade, 'Campinas', fonte: :cnpj)
    expect(memorias.bloco(conta, admin)).to include('Cidade: Campinas (fonte pública)')

    fato.corrigir('Jundiaí', autor: admin)
    expect(memorias.bloco(conta, admin)).to include('Cidade: Jundiaí')
    expect(memorias.bloco(conta, admin)).not_to include('(fonte pública)')
  end

  it 'os 8 fatos no tamanho máximo somam perto de 2 mil caracteres' do
    memorias::CHAVES.each_key { |chave| perfil.gravar(chave, 'x' * 200, fonte: :site) }

    expect(memorias.bloco(conta, admin).length).to be <= 2_200
  end
end
