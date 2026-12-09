import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { nextTick } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import InsuranceAgentTab from './InsuranceAgentTab.vue';

const api = vi.hoisted(() => ({
  getQuoteAgent: vi.fn(),
  createQuoteAgent: vi.fn(),
  updateQuoteAgent: vi.fn(),
}));
// Permissões por chave: `insurance_manage` (criar) e `autonomia_manage` (abrir o agente e escolher o canal).
const permissoes = vi.hoisted(() => ({
  insurance_manage: true,
  autonomia_manage: true,
}));
vi.mock('dashboard/composables/useCanManage', async () => {
  const { computed } = await import('vue');
  return { useCanManage: chave => computed(() => permissoes[chave]) };
});

vi.mock('dashboard/api/autonomiaInsurance', () => ({ default: api }));
const useAlert = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables', () => ({ useAlert }));
// A gaveta (TeleportWithDirection) lê a direção do texto na loja.
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return { useMapGetter: () => computed(() => false) };
});
vi.mock('shared/composables/useBranding', async () => {
  const { ref } = await import('vue');
  return { useBranding: () => ({ installationName: ref('Hub2You') }) };
});

const push = vi.hoisted(() => vi.fn());
vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));

// A ABA DEIXOU DE SER CARTAZ. Até 08/09/2026 o botão "Criar Agente de Cotação" só navegava para o
// construtor conversacional, e quem clicasse saía de lá com um agente `custom` sem ferramenta de
// cotação — igual a qualquer outro, e sem saber cotar.
//
// Estes exemplos travam que ela CRIA, que não deixa criar dois, e que a recusa do servidor volta ao campo que ele
// apontou. #3518: a criação é a gaveta com o formulário da corretora (DadosDaCorretoraForm), e depois de criada a aba
// mostra "Corretora e equipe" com "Alterar".
const criado = {
  id: 1,
  name: 'Mia',
  agent_type: 'insurance_quote',
  enabled: true,
  specialists: [{ slug: 'cotacao_auto', name: 'Cotação de automóvel' }],
};

// O `NextButton` recebe o rótulo por prop e não o expõe como texto do <button>; sem o stub não há
// como distinguir um botão do outro. E o i18n do vitest devolve a CHAVE, não a tradução — por isso
// as asserções falam em `INSURANCE.AGENT.…` e não em português. Quem julga a cópia é o
// `copy.spec.js` da aba Conexões, que monta o i18n completo.
const montar = async () => {
  const wrapper = mount(InsuranceAgentTab, {
    attachTo: document.body,
    global: {
      stubs: {
        NextButton: {
          props: ['label', 'disabled', 'isLoading'],
          template:
            '<button :disabled="disabled" @click="$emit(\'click\')">{{ label }}</button>',
        },
      },
    },
  });
  await flushPromises();
  return wrapper;
};

const botao = (wrapper, chave) =>
  wrapper.findAll('button').find(b => b.text().includes(chave));

// A gaveta vai para o body (TeleportWithDirection).
const no = seletor => document.querySelector(seletor);
const digitar = async (nome, valor) => {
  const elemento = no(`[data-campo="${nome}"]`);
  elemento.value = valor;
  elemento.dispatchEvent(new Event('input'));
  await nextTick();
};

const abrirCriar = async wrapper => {
  await wrapper.get('[data-criar-lia]').trigger('click');
  await flushPromises();
};

const preencher = async wrapper => {
  await abrirCriar(wrapper);
  await digitar('nome_agente', 'Mia');
  await digitar('nome_corretora', 'Corretora Exemplo');
};

const enviar = async () => {
  no('[data-criar-enviar]').click();
  await flushPromises();
};

const recusa = dados =>
  Object.assign(new Error('422'), { response: { status: 422, data: dados } });

describe('InsuranceAgentTab', () => {
  let wrapper;

  beforeEach(() => {
    Object.values(api).forEach(fn => fn.mockReset());
    push.mockReset();
    permissoes.insurance_manage = true;
    permissoes.autonomia_manage = true;
    api.getQuoteAgent.mockResolvedValue({ data: { payload: null } });
  });

  afterEach(() => {
    wrapper?.unmount();
    document.body.innerHTML = '';
  });

  it('nao mostra o formulario antes de alguem pedir', async () => {
    wrapper = await montar();

    expect(no('[data-campo="nome_agente"]')).toBeNull();
    expect(wrapper.find('[data-criar-lia]').exists()).toBe(true);
  });

  // #3518: o mesmo formulário do agente contratado, sem o "Passo 1 de 3" dele.
  it('abre o formulario da corretora na gaveta ao pedir para criar', async () => {
    wrapper = await montar();
    await abrirCriar(wrapper);

    ['nome_agente', 'nome_corretora', 'sobre_corretora'].forEach(campo =>
      expect(no(`[data-campo="${campo}"]`)).not.toBeNull()
    );
    expect(no('[data-jeito-de-atender]')).not.toBeNull();
    expect(no('[data-passo]').textContent).toContain('CREATE.PASSO');
  });

  // O servidor recusa nome vazio; o formulário pega antes e não chama a API.
  it('nao cria sem o nome da corretora', async () => {
    wrapper = await montar();
    await abrirCriar(wrapper);
    await enviar();

    expect(api.createQuoteAgent).not.toHaveBeenCalled();
    // O nome do agente vem sugerido; o da corretora, não.
    expect(no('[data-campo="nome_agente"]').value).not.toBe('');
    expect(
      no('[data-campo="nome_corretora"]').getAttribute('aria-invalid')
    ).toBe('true');
  });

  it('manda o que a corretora respondeu, com o jeito e os dias da equipe', async () => {
    api.createQuoteAgent.mockResolvedValue({ data: { payload: criado } });
    wrapper = await montar();
    await preencher(wrapper);
    await enviar();

    const [campos] = api.createQuoteAgent.mock.calls[0];
    expect(campos).toMatchObject({
      nomeAgente: 'Mia',
      nomeCorretora: 'Corretora Exemplo',
      sobreCorretora: '',
      comportamento: 'consultivo',
    });
    expect(campos.horarioEquipe).toHaveLength(7);
  });

  // O objetivo é a Lia atendendo: criada sem canal, quem pode escolher vai direto para a escolha.
  it('criada, leva quem pode a escolher onde ela atende', async () => {
    api.createQuoteAgent.mockResolvedValue({
      data: { payload: { ...criado, tem_onde_trabalhar: false } },
    });
    wrapper = await montar();
    await preencher(wrapper);
    await enviar();

    expect(push).toHaveBeenCalledWith({
      name: 'autonomia_agent_panel',
      params: { agentId: 1, tab: 'channels' },
    });
    expect(no('[data-campo="nome_agente"]')).toBeNull();
  });

  it('criada por quem nao escolhe canal, mostra o agente e a quem pedir', async () => {
    permissoes.autonomia_manage = false;
    api.createQuoteAgent.mockResolvedValue({
      data: { payload: { ...criado, tem_onde_trabalhar: false } },
    });
    wrapper = await montar();
    await preencher(wrapper);
    await enviar();

    expect(push).not.toHaveBeenCalled();
    expect(wrapper.find('[data-agente-existe]').exists()).toBe(true);
    expect(wrapper.find('[data-pedir-canal]').exists()).toBe(true);
  });

  it('diz que criou e o passo seguinte', async () => {
    api.createQuoteAgent.mockResolvedValue({ data: { payload: criado } });
    wrapper = await montar();
    await preencher(wrapper);
    await enviar();

    expect(useAlert).toHaveBeenCalledWith('INSURANCE.AGENT.CREATE.FEITO');
  });

  // Sem a leitura, a aba não sabe se a Lia existe: não oferece "Criar" por engano, e oferece tentar de novo.
  it('quando a leitura falha, nao oferece criar e tenta de novo', async () => {
    api.getQuoteAgent.mockRejectedValueOnce(new Error('rede'));
    wrapper = await montar();

    expect(wrapper.find('[data-criar-lia]').exists()).toBe(false);
    expect(wrapper.find('[data-leitura-falhou]').exists()).toBe(true);
    await botao(wrapper, 'ACTIONS.RETRY').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-criar-lia]').exists()).toBe(true);
  });

  // Um por conta. Oferecer "criar" a quem já tem produziria o 409 na cara do usuário.
  it('nao oferece criar quando ja existe', async () => {
    api.getQuoteAgent.mockResolvedValue({ data: { payload: criado } });
    wrapper = await montar();

    expect(wrapper.find('[data-criar-lia]').exists()).toBe(false);
    expect(botao(wrapper, 'ACTIONS.OPEN_AGENT')).toBeTruthy();
    expect(wrapper.find('[data-agente-existe]').exists()).toBe(true);
    expect(wrapper.find('[data-sem-canal]').exists()).toBe(false);
  });

  it('sem permissao da Cotacao e sem agente, diz a quem pedir', async () => {
    permissoes.insurance_manage = false;
    wrapper = await montar();

    expect(wrapper.find('[data-criar-lia]').exists()).toBe(false);
    expect(wrapper.find('[data-sem-permissao]').exists()).toBe(true);
  });

  // #1525 — "Abrir o agente" levava à lista, e o cartão da lista voltava para cá. Com canal, leva à
  // página do agente, sem abrir a escolha de canal.
  it('abre a pagina do agente quando ele ja tem canal', async () => {
    api.getQuoteAgent.mockResolvedValue({
      data: {
        payload: { ...criado, status: 'active', tem_onde_trabalhar: true },
      },
    });
    wrapper = await montar();

    await botao(wrapper, 'ACTIONS.OPEN_AGENT').trigger('click');

    expect(push).toHaveBeenCalledWith({
      name: 'autonomia_agent_panel',
      params: { agentId: 1 },
    });
  });

  // Nasce parada e sem canal: a aba diz isso e convida a escolher onde ela atende.
  it('convida a escolher onde o agente atende quando ele ainda nao tem canal', async () => {
    api.getQuoteAgent.mockResolvedValue({
      data: {
        payload: {
          ...criado,
          status: 'paused',
          enabled: false,
          tem_onde_trabalhar: false,
        },
      },
    });
    wrapper = await montar();

    expect(wrapper.find('[data-sem-canal]').text()).toContain(
      'EXISTING.NO_CHANNEL'
    );
    // `botao` procura por trecho, e OPEN_AGENT é trecho de OPEN_AGENTS ("Ver meus agentes"): aqui, texto exato.
    const rotulos = wrapper.findAll('button').map(b => b.text());
    expect(rotulos).not.toContain('INSURANCE.AGENT.ACTIONS.OPEN_AGENT');
    expect(rotulos).toContain('INSURANCE.AGENT.ACTIONS.OPEN_AGENTS');
    await botao(wrapper, 'ACTIONS.CHOOSE_CHANNEL').trigger('click');

    expect(push).toHaveBeenCalledWith({
      name: 'autonomia_agent_panel',
      params: { agentId: 1, tab: 'channels' },
    });
    expect(wrapper.find('[data-pedir-canal]').exists()).toBe(false);
  });

  // Escolher o canal e abrir o agente pedem a permissão de agentes (o gate da rota e da gaveta). Sem ela,
  // nenhum dos dois botões, e o aviso diz a quem pedir.
  it('sem permissao de agentes, avisa a quem pedir em vez de oferecer o canal', async () => {
    permissoes.autonomia_manage = false;
    api.getQuoteAgent.mockResolvedValue({
      data: {
        payload: {
          ...criado,
          status: 'paused',
          enabled: false,
          tem_onde_trabalhar: false,
        },
      },
    });
    wrapper = await montar();

    const rotulos = wrapper.findAll('button').map(b => b.text());
    expect(rotulos).not.toContain('INSURANCE.AGENT.ACTIONS.CHOOSE_CHANNEL');
    expect(rotulos).not.toContain('INSURANCE.AGENT.ACTIONS.OPEN_AGENT');
    expect(wrapper.find('[data-pedir-canal]').text()).toContain(
      'EXISTING.ASK_ADMIN'
    );
    // Um texto só: sem a escolha de canal, a aba não manda escolher o canal.
    expect(wrapper.find('[data-sem-canal]').exists()).toBe(false);
    expect(push).not.toHaveBeenCalled();
  });

  it('sem permissao de agentes e com canal, nao oferece abrir o agente nem avisa', async () => {
    permissoes.autonomia_manage = false;
    api.getQuoteAgent.mockResolvedValue({
      data: {
        payload: { ...criado, status: 'active', tem_onde_trabalhar: true },
      },
    });
    wrapper = await montar();

    const rotulos = wrapper.findAll('button').map(b => b.text());
    expect(rotulos).not.toContain('INSURANCE.AGENT.ACTIONS.OPEN_AGENT');
    expect(wrapper.find('[data-pedir-canal]').exists()).toBe(false);
  });

  // 409 não é falha: alguém clicou duas vezes, ou já havia um. Mostrar erro sobre algo que a própria
  // tela pediu seria culpar o usuário pelo que o sistema já sabia.
  it('trata "ja existe" mostrando o que existe e avisando, sem levar a outro agente', async () => {
    api.createQuoteAgent.mockRejectedValue({
      response: {
        status: 409,
        data: { payload: { ...criado, name: 'Clara' } },
      },
    });
    wrapper = await montar();
    await preencher(wrapper);
    await enviar();

    expect(wrapper.find('[data-agente-existe]').exists()).toBe(true);
    expect(wrapper.find('[data-ja-existia]').exists()).toBe(true);
    expect(push).not.toHaveBeenCalled();
    expect(no('[data-campo="nome_agente"]')).toBeNull();
  });

  // A recusa volta ao campo que o servidor apontou, com o texto do produto e nunca o `detail` do servidor.
  it('marca o campo que o servidor recusou, sem mostrar o detalhe', async () => {
    api.createQuoteAgent.mockRejectedValue(
      recusa({
        error: 'nome_invalido',
        code: 'marcador',
        campo: 'nome_corretora',
        detail: 'nome da corretora contém um marcador reservado',
      })
    );
    wrapper = await montar();
    await preencher(wrapper);
    await enviar();

    expect(
      no('[data-campo="nome_corretora"]').getAttribute('aria-invalid')
    ).toBe('true');
    expect(document.body.textContent).not.toContain('marcador reservado');
    // O formulário fica aberto, com o que a pessoa escreveu.
    expect(no('[data-campo="nome_agente"]').value).toBe('Mia');
  });

  it('sem resposta do servidor, a mensagem geral no topo e o formulario aberto', async () => {
    api.createQuoteAgent.mockRejectedValue({
      response: { status: 500, data: {} },
    });
    wrapper = await montar();
    await preencher(wrapper);
    await enviar();

    expect(no('[data-erro-do-formulario]')).not.toBeNull();
    expect(no('[data-campo="nome_corretora"]').value).toBe('Corretora Exemplo');
  });

  // #3518 — depois de criada: "Corretora e equipe" com "Alterar" em cada linha, e a gaveta grava pelo PATCH.
  describe('com a Lia criada', () => {
    const comEscolhas = {
      ...criado,
      tem_onde_trabalhar: true,
      cotacao: {
        nome_corretora: 'Corretora Exemplo',
        sobre_corretora: '',
        comportamento: 'objetivo',
        horario: 'de segunda a sexta, das 09h às 18h',
      },
    };

    beforeEach(() => {
      api.getQuoteAgent.mockResolvedValue({ data: { payload: comEscolhas } });
    });

    it('mostra a corretora, o jeito e o horario em texto da Lia antiga', async () => {
      wrapper = await montar();

      const bloco = wrapper.get('[data-corretora-e-equipe]');
      expect(bloco.text()).toContain('Corretora Exemplo');
      expect(bloco.find('[data-horario-em-texto]').text()).toBe(
        'de segunda a sexta, das 09h às 18h'
      );
      expect(bloco.find('[data-sem-sobre]').exists()).toBe(true);
      expect(bloco.find('[data-alterar-corretora]').exists()).toBe(true);
    });

    it('quem so ve a Cotacao le sem os botoes', async () => {
      permissoes.insurance_manage = false;
      wrapper = await montar();

      const bloco = wrapper.get('[data-corretora-e-equipe]');
      expect(bloco.find('[data-alterar-corretora]').exists()).toBe(false);
      expect(bloco.find('[data-alterar-horario]').exists()).toBe(false);
      // #3574: sem o "Alterar", o bloco diz a quem pedir.
      expect(bloco.find('[data-pedir-alteracao]').exists()).toBe(true);
    });

    it('com quem gerencia, nao diz a quem pedir', async () => {
      wrapper = await montar();

      expect(wrapper.find('[data-pedir-alteracao]').exists()).toBe(false);
    });

    // #3574: o aviso do 409 ("o que você preencheu não foi usado") some depois de alterar.
    it('tira o aviso de ja existia depois de alterar', async () => {
      api.getQuoteAgent.mockResolvedValue({ data: { payload: null } });
      api.createQuoteAgent.mockRejectedValue({
        response: { status: 409, data: { payload: comEscolhas } },
      });
      api.updateQuoteAgent.mockResolvedValue({
        data: { payload: comEscolhas },
      });
      wrapper = await montar();
      await preencher(wrapper);
      await enviar();
      expect(wrapper.find('[data-ja-existia]').exists()).toBe(true);

      await wrapper.get('[data-alterar-jeito]').trigger('click');
      await flushPromises();
      no('[data-salvar-cotacao]').click();
      await flushPromises();

      expect(wrapper.find('[data-ja-existia]').exists()).toBe(false);
    });

    it('altera o horario e mostra o que o servidor devolveu', async () => {
      api.updateQuoteAgent.mockResolvedValue({
        data: {
          payload: {
            ...comEscolhas,
            cotacao: { ...comEscolhas.cotacao, horario: 'novo' },
          },
        },
      });
      wrapper = await montar();
      await wrapper.get('[data-alterar-horario]').trigger('click');
      await flushPromises();
      // A Lia antiga tem o horário só em texto: a gaveta mostra o que está escrito antes dos dias.
      expect(no('[data-horario-de-antes]').textContent).toContain(
        'HORARIO_DE_ANTES'
      );
      no('[data-salvar-cotacao]').click();
      await flushPromises();

      // Só o horário vai: o servidor mantém o nome, a apresentação e o jeito como estão guardados.
      const [campos] = api.updateQuoteAgent.mock.calls[0];
      expect(Object.keys(campos)).toEqual(['horarioEquipe']);
      expect(campos.horarioEquipe).toHaveLength(7);
      expect(no('[data-salvar-cotacao]')).toBeNull();
      expect(wrapper.get('[data-horario-em-texto]').text()).toBe('novo');
    });

    // #3504 PR 4 — o que a Lia pergunta: o básico com cadeado e as que a corretora liga, gravadas no toque.
    const perguntas = ligadas => ({
      auto: [
        { id: 'placa', bloco: 'basico', fixa: true, tirada: false },
        {
          id: 'uso',
          bloco: 'carro',
          fixa: false,
          tirada: !ligadas.includes('uso'),
        },
        {
          id: 'kit_gas',
          bloco: 'carro',
          fixa: false,
          tirada: !ligadas.includes('kit_gas'),
        },
      ],
    });
    const comPerguntas = ligadas => ({
      ...comEscolhas,
      cotacao: { ...comEscolhas.cotacao, perguntas: perguntas(ligadas) },
    });

    it('mostra o que a Lia pergunta e quantas a corretora ligou', async () => {
      api.getQuoteAgent.mockResolvedValue({
        data: { payload: comPerguntas(['uso']) },
      });
      wrapper = await montar();

      const linha = wrapper.get('[data-perguntas-da-lia]');
      expect(linha.text()).toContain('PERGUNTAS.BASICO');
      expect(linha.get('[data-a-mais]').text()).toContain('PERGUNTAS.RESUMO');
      expect(linha.find('[data-alterar-perguntas]').exists()).toBe(true);
    });

    it('liga uma pergunta no toque e manda so os ids ligados', async () => {
      api.getQuoteAgent.mockResolvedValue({
        data: { payload: comPerguntas([]) },
      });
      api.updateQuoteAgent.mockResolvedValue({
        data: { payload: comPerguntas(['uso']) },
      });
      wrapper = await montar();
      expect(wrapper.get('[data-a-mais]').text()).toContain('SO_O_BASICO');
      await wrapper.get('[data-alterar-perguntas]').trigger('click');
      await flushPromises();

      const uso = [...document.querySelectorAll('[role="switch"]')].find(el =>
        el.textContent.includes('ITENS.uso')
      );
      uso.click();
      await flushPromises();

      expect(api.updateQuoteAgent).toHaveBeenCalledWith({
        perguntas: { auto: ['uso'] },
      });
      // A gaveta fica aberta e a página já conta a ligada.
      expect(no('[data-perguntas-pronto]')).not.toBeNull();
      expect(wrapper.get('[data-a-mais]').text()).toContain('RESUMO');
    });

    it('quando a lista mudou no servidor, rele e avisa em vez de pedir para tentar de novo', async () => {
      api.getQuoteAgent.mockResolvedValue({
        data: { payload: comPerguntas([]) },
      });
      api.updateQuoteAgent.mockRejectedValue({
        response: { status: 422, data: { code: 'perguntas' } },
      });
      wrapper = await montar();
      await wrapper.get('[data-alterar-perguntas]').trigger('click');
      await flushPromises();
      [...document.querySelectorAll('[role="switch"]')]
        .find(el => el.textContent.includes('ITENS.uso'))
        .click();
      await flushPromises();

      expect(api.getQuoteAgent).toHaveBeenCalledTimes(2);
      expect(no('[data-erro-perguntas]').textContent).toContain(
        'PERGUNTAS.ERRO'
      );
      // #3574: um aviso só, o da lista nova (sem o "toque de novo", que voltaria com a mesma recusa).
      expect(no('[data-erro-perguntas]').textContent).not.toContain(
        'ERRO_GRAVAR'
      );
      expect(no('[data-carregar-perguntas]')).toBeNull();
      // É aviso, não falha: âmbar.
      expect(no('[data-erro-perguntas]').className).toContain('bg-n-amber-2');
    });

    const abrirETocar = async () => {
      wrapper = await montar();
      await wrapper.get('[data-alterar-perguntas]').trigger('click');
      await flushPromises();
      [...document.querySelectorAll('[role="switch"]')]
        .find(el => el.textContent.includes('ITENS.uso'))
        .click();
      await flushPromises();
    };

    it('quando a releitura falha de novo, diz o que fazer e mantém o botão', async () => {
      api.getQuoteAgent
        .mockResolvedValueOnce({ data: { payload: comPerguntas([]) } })
        .mockRejectedValueOnce(new Error('rede'))
        .mockRejectedValueOnce(new Error('rede'));
      api.updateQuoteAgent.mockRejectedValue({
        response: { status: 422, data: { code: 'perguntas' } },
      });
      await abrirETocar();
      // A lista fica só para ler enquanto a certa não chega: tocar voltaria com a mesma recusa.
      expect(document.querySelectorAll('[role="switch"]')).toHaveLength(0);

      no('[data-carregar-perguntas]').click();
      await flushPromises();

      expect(no('[data-erro-perguntas]').textContent).toContain(
        'ERRO_RELER_DE_NOVO'
      );
      expect(no('[data-carregar-perguntas]')).not.toBeNull();
    });

    it('quando a releitura falha por permissão, não oferece carregar de novo', async () => {
      api.getQuoteAgent
        .mockResolvedValueOnce({ data: { payload: comPerguntas([]) } })
        .mockRejectedValueOnce({ response: { status: 403 } });
      api.updateQuoteAgent.mockRejectedValue({
        response: { status: 422, data: { code: 'perguntas' } },
      });
      await abrirETocar();

      expect(no('[data-erro-perguntas]').textContent).toContain(
        'ERRO_PERMISSAO'
      );
      expect(no('[data-carregar-perguntas]')).toBeNull();
      // A lista antiga continua só para ler: tocar voltaria com a mesma recusa.
      expect(document.querySelectorAll('[role="switch"]')).toHaveLength(0);
    });

    it('quando a lista mudou e a releitura falha, oferece carregar de novo', async () => {
      api.getQuoteAgent
        .mockResolvedValueOnce({ data: { payload: comPerguntas([]) } })
        .mockRejectedValueOnce(new Error('rede'))
        .mockResolvedValueOnce({ data: { payload: comPerguntas([]) } });
      api.updateQuoteAgent.mockRejectedValue({
        response: { status: 422, data: { code: 'perguntas' } },
      });
      wrapper = await montar();
      await wrapper.get('[data-alterar-perguntas]').trigger('click');
      await flushPromises();
      [...document.querySelectorAll('[role="switch"]')]
        .find(el => el.textContent.includes('ITENS.uso'))
        .click();
      await flushPromises();

      expect(no('[data-erro-perguntas]').textContent).toContain(
        'PERGUNTAS.ERRO_RELER'
      );
      no('[data-carregar-perguntas]').click();
      await flushPromises();

      expect(api.getQuoteAgent).toHaveBeenCalledTimes(3);
      expect(no('[data-carregar-perguntas]')).toBeNull();
      expect(no('[data-erro-perguntas]').textContent).toContain(
        'PERGUNTAS.ERRO'
      );
    });

    it('altera a corretora sem mandar o nome do agente', async () => {
      api.updateQuoteAgent.mockResolvedValue({
        data: { payload: comEscolhas },
      });
      wrapper = await montar();
      await wrapper.get('[data-alterar-corretora]').trigger('click');
      await flushPromises();
      await digitar('sobre_corretora', 'Atendemos todo o Vale.');
      no('[data-salvar-cotacao]').click();
      await flushPromises();

      expect(api.updateQuoteAgent).toHaveBeenCalledWith({
        nomeCorretora: 'Corretora Exemplo',
        sobreCorretora: 'Atendemos todo o Vale.',
      });
    });
  });
});
