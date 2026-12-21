require 'rails_helper'

# #3273 — as falhas da Justos nas ferramentas do Seguro Auto, no padrão das falhas do Seguro Viagem: nota privada uma
# vez por conversa e ação, recusa registrada, acesso marcado quando é o acesso, e a mensagem da Justos só ao modelo.
RSpec.describe Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoAuto do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversa) { create(:conversation, account: account, inbox: inbox) }
  let(:contratado) { Autonomia::Agents::Agent.create!(account: account, name: 'Contratado', agent_type: 'custom') }
  let!(:acesso) do
    # O `let!` roda antes do `before`: login e senha são colunas cifradas, e a CI não tem as chaves do cofre.
    enable_test_encryption!
    Autonomia::Agents::AcessoDaSeguradora.create!(account: account, agent: contratado, seguradora: 'justos',
                                                  login: 'corretora-teste', senha: '12345678000190', estado: 'ok')
  end

  def erro(codigo, mensagem = nil, status: nil)
    Autonomia::Seguradoras::Justos::Cliente::Erro.new(codigo, mensagem_da_seguradora: mensagem, status: status)
  end

  def tratar(codigo, mensagem = nil, acao: 'cotar_seguro_auto')
    described_class.tratar(erro(codigo, mensagem), acao: acao, agent: contratado, conversation: conversa)
  end

  def propor(codigo, mensagem = nil, cotacao_id: 11, status: nil)
    described_class.tratar_proposta(erro(codigo, mensagem, status: status), acao: 'gerar_proposta_seguro_auto', agent: contratado,
                                                                            conversation: conversa, cotacao_id: cotacao_id)
  end

  def notas
    conversa.messages.where(private: true)
  end

  describe 'tratar' do
    it 'acesso recusado marca o acesso e deixa uma nota por conversa' do
      expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar)
        .with('acesso_recusado', hash_including(slug: 'cotar_seguro_auto', conversa: conversa.id)).twice

      2.times { tratar('acesso_recusado') }

      expect(acesso.reload).to have_attributes(estado: 'recusado', motivo: 'acesso_recusado')
      expect(notas.pluck(:content)).to eq([I18n.t('autonomia.contratados.justos.notas.acesso_recusado')])
    end

    it 'acesso recusado limpa as capacidades e manda passar para a equipe' do
      acesso.update!(capacidades: { 'algo' => true })

      expect(tratar('acesso_recusado')).to eq(described_class::TEXTO_PASSAR)
      expect(acesso.reload.capacidades).to eq({})
    end

    it 'o texto e a nota não trazem a credencial nem o status' do
      texto = tratar('acesso_recusado')

      expect(texto).not_to include('401', 'corretora-teste', '12345678000190')
      expect(notas.first.content).not_to include('corretora-teste', '12345678000190')
    end

    it 'acesso recusado sem acesso gravado não levanta e ainda devolve o texto' do
      acesso.destroy!

      expect(tratar('acesso_recusado')).to eq(described_class::TEXTO_PASSAR)
      expect(notas.count).to eq(1)
    end

    it 'acesso que não grava: loga só a classe do erro e segue com o texto' do
      allow(contratado).to receive(:acesso_da_seguradora).and_return(acesso)
      allow(acesso).to receive(:update!).and_raise(ActiveRecord::RecordInvalid.new(acesso))
      allow(Rails.logger).to receive(:warn).and_call_original

      expect(tratar('acesso_recusado')).to eq(described_class::TEXTO_PASSAR)
      expect(Rails.logger).to have_received(:warn).with(
        "[autonomia][seguro_auto] acesso_nao_marcado agente=#{contratado.id} conv=#{conversa.id} ActiveRecord::RecordInvalid"
      )
    end

    it 'indisponível: nota uma vez, não mexe no acesso, registra e manda tentar de novo' do
      expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar)
        .with('indisponivel', hash_including(slug: 'cotar_seguro_auto', conversa: conversa.id)).twice

      textos = Array.new(2) { tratar('indisponivel') }

      expect(textos.uniq).to eq([described_class::TEXTO_INDISPONIVEL])
      expect(acesso.reload.estado).to eq('ok')
      expect(notas.pluck(:content)).to eq([I18n.t('autonomia.contratados.justos.notas.indisponivel')])
    end

    it 'a mesma falha em outra ação da mesma conversa vira outra nota' do
      2.times { tratar('indisponivel') }
      2.times { tratar('indisponivel', acao: 'simular_seguro_auto') }

      expect(notas.count).to eq(2)
    end

    # #4019: a primeira falha manda tentar de novo; a nota só vem quando o agente desiste.
    it 'indisponível uma vez só (a nova tentativa deu certo): sem nota, recusa registrada' do
      expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar).with('indisponivel', hash_including(slug: 'cotar_seguro_auto'))

      expect(tratar('indisponivel')).to eq(described_class::TEXTO_INDISPONIVEL)
      expect(notas.count).to eq(0)
    end

    it 'a Justos fora em duas ações seguidas também é desistência: a conta é da conversa' do
      tratar('indisponivel')
      tratar('indisponivel', acao: 'simular_seguro_auto')

      expect(notas.count).to eq(1)
    end

    it 'pedido inválido não vai à nota: a mensagem da Justos vai só ao modelo, rotulada como dado' do
      expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar).with('pedido_invalido', hash_including(slug: 'cotar_seguro_auto'))

      texto = tratar('pedido_invalido', 'CEP inválido')

      expect(texto).to start_with(described_class::TEXTO_INVALIDO)
      expect(texto).to include('"CEP inválido"', Autonomia::Agents::Tools::Recusa::AVISO_DE_DADO_EXTERNO)
      expect(notas.count).to eq(0)
      expect(acesso.reload.estado).to eq('ok')
    end

    it 'pedido inválido sem mensagem (nil ou só espaços): só o texto fixo' do
      expect(tratar('pedido_invalido')).to eq(described_class::TEXTO_INVALIDO_SEM_RESPOSTA)
      expect(tratar('pedido_invalido', '   ')).to eq(described_class::TEXTO_INVALIDO_SEM_RESPOSTA)
    end

    it 'carro modificado (450): nota do perfil uma vez, registra veiculo_modificado e manda passar' do
      expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar)
        .with('veiculo_modificado', hash_including(slug: 'cotar_seguro_auto', conversa: conversa.id)).twice

      textos = Array.new(2) { tratar('veiculo_modificado') }

      expect(textos.uniq).to eq([described_class::TEXTO_MODIFICADO])
      motivo = I18n.t('autonomia.contratados.justos.perfil.modificado')
      expect(notas.pluck(:content)).to eq([I18n.t('autonomia.contratados.justos.notas.fora_do_perfil', motivo: motivo)])
    end

    it 'não encontrado que chega aqui é tratado como indisponível' do
      expect(tratar('nao_encontrado')).to eq(described_class::TEXTO_INDISPONIVEL)
    end
  end

  # T12 correção 1: o 4xx fora do `POST /brokers/quote` nunca manda pedir dado ao cliente.
  describe 'fora_da_cotacao' do
    it 'pedido inválido vira indisponível, sem a mensagem da Justos' do
      convertido = described_class.fora_da_cotacao(erro('pedido_invalido', 'CPF inválido', status: 422))

      expect(convertido).to have_attributes(codigo: 'indisponivel', mensagem_da_seguradora: nil)
      expect(described_class.tratar(convertido, acao: 'cotar_seguro_auto', agent: contratado, conversation: conversa))
        .to eq(described_class::TEXTO_INDISPONIVEL)
    end

    it 'os outros códigos passam iguais' do
      original = erro('acesso_recusado')

      expect(described_class.fora_da_cotacao(original)).to be(original)
    end
  end

  describe 'tratar_proposta' do
    it '4xx do convert: proposta_recusada com nota que leva o código da recusa e não a mensagem da Justos' do
      expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar)
        .with('proposta_recusada', hash_including(slug: 'gerar_proposta_seguro_auto', conversa: conversa.id, detalhe: '422')).twice

      textos = Array.new(2) { propor('pedido_invalido', 'risco recusado pela análise', status: 422) }

      expect(textos.uniq).to eq([described_class::TEXTO_PROPOSTA_RECUSADA])
      expect(textos.first).not_to include('risco recusado', described_class::TEXTO_INVALIDO, '422')
      expect(notas.pluck(:content)).to eq([I18n.t('autonomia.contratados.justos.notas.proposta_recusada', codigo: '422')])
      expect(notas.first.content).not_to include('risco recusado')
      expect(acesso.reload.estado).to eq('ok')
    end

    it 'recusa sem status (o pedido nem saiu): a nota diz que não foi enviado' do
      propor('pedido_invalido')

      sem_codigo = I18n.t('autonomia.contratados.justos.notas.sem_codigo')
      expect(notas.pluck(:content)).to eq([I18n.t('autonomia.contratados.justos.notas.proposta_recusada', codigo: sem_codigo)])
    end

    it 'a recusa em outra cotação da conversa (o cliente cotou de novo) vira outra nota' do
      propor('pedido_invalido')
      propor('pedido_invalido', cotacao_id: 12)

      expect(notas.count).to eq(2)
    end

    it 'acesso recusado e carro modificado no convert seguem como em tratar (a Justos disse que não aceitou)' do
      expect(propor('acesso_recusado')).to eq(described_class::TEXTO_PASSAR)
      expect(propor('veiculo_modificado')).to eq(described_class::TEXTO_MODIFICADO)
      expect(acesso.reload.estado).to eq('recusado')
    end

    it 'convert com timeout: nota, sem texto de tentar de novo' do
      expect(Autonomia::Agents::Tools::Recusa).to receive(:registrar)
        .with('proposta_auto_incerta', hash_including(slug: 'gerar_proposta_seguro_auto', conversa: conversa.id)).twice

      textos = Array.new(2) { propor('indisponivel') }

      expect(textos.uniq).to eq([described_class::TEXTO_PROPOSTA_INCERTA])
      expect(textos.first).not_to include(described_class::TEXTO_INDISPONIVEL, 'Tente')
      expect(textos.first).to include('Não tente de novo')
      expect(notas.pluck(:content)).to eq([I18n.t('autonomia.contratados.justos.notas.proposta_incerta')])
      expect(acesso.reload.estado).to eq('ok')
    end

    it 'convert incerto em outra cotação da conversa vira outra nota' do
      propor('indisponivel')
      propor('indisponivel', cotacao_id: 12)

      expect(notas.count).to eq(2)
    end

    it 'sem cotacao_id é erro de programação' do
      expect { propor('pedido_invalido', cotacao_id: nil) }.to raise_error(ArgumentError)
      expect(notas.count).to eq(0)
    end
  end

  describe 'nota_fora_do_perfil' do
    it 'diz o motivo e sai uma vez por conversa, qualquer que seja o motivo' do
      described_class.nota_fora_do_perfil(conversation: conversa, motivo: 'aplicativo')
      described_class.nota_fora_do_perfil(conversation: conversa, motivo: 'fipe')

      motivo = I18n.t('autonomia.contratados.justos.perfil.aplicativo')
      expect(notas.pluck(:content)).to eq([I18n.t('autonomia.contratados.justos.notas.fora_do_perfil', motivo: motivo)])
    end

    it 'todo motivo do perfil tem texto nos dois idiomas' do
      %i[en pt_BR].each do |idioma|
        described_class::MOTIVOS_DO_PERFIL.each do |motivo|
          expect(I18n.t("autonomia.contratados.justos.perfil.#{motivo}", locale: idioma, raise: true)).to be_a(String)
        end
      end
    end

    # #3279: a nota roda em job, onde o idioma é o padrão (inglês); a equipe da conta brasileira lia a nota em inglês.
    it 'sai no idioma da conta, não no padrão do job' do
      account.update!(locale: 'pt_BR')

      I18n.with_locale(:en) { described_class.nota_fora_do_perfil(conversation: conversa, motivo: 'aplicativo') }

      expect(notas.pluck(:content)).to eq(['Fora do perfil Justos: uso por aplicativo. O agente não cotou e passou a conversa para a equipe.'])
    end

    it 'motivo desconhecido é erro de programação' do
      expect { described_class.nota_fora_do_perfil(conversation: conversa, motivo: 'outro') }.to raise_error(ArgumentError)
    end
  end
end
