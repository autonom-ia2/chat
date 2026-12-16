import { nextTick } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import ContratadoModeloPage from '../../pages/ContratadoModeloPage.vue';
import {
  diasDaEquipe,
  horarioParaOServidor,
} from '../../utils/horarioDaEquipe';

// #3211 (Tarefa 27) — a página do agente pronto e o passo 1 (os dados da corretora). O servidor recusa com
// 422 { error, code, campo } (R14): o campo destacado é o `campo` da resposta; `campo` nulo vai para o topo.
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return { useMapGetter: () => computed(() => false) };
});
const router = vi.hoisted(() => ({ push: vi.fn() }));
vi.mock('vue-router', () => ({ useRouter: () => router }));
const papel = vi.hoisted(() => ({ admin: true }));
vi.mock('dashboard/composables/useAdmin', async () => {
  const { computed } = await import('vue');
  return { useAdmin: () => ({ isAdmin: computed(() => papel.admin) }) };
});
const api = vi.hoisted(() => ({ contratar: vi.fn(), lista: vi.fn() }));
vi.mock('dashboard/api/autonomia/contratados', () => ({ default: api }));

const UNIVERSAL = 'seguro_viagem_universal';
// #3505: sem mexer no horário da equipe, vai o padrão (seg. a sex., 09:00 às 18:00).
const HORARIO_PADRAO = horarioParaOServidor(diasDaEquipe());
// O plano do modelo como o catálogo manda (#3270): sem ele, a página não deixa contratar.
const PLANO = {
  dias_gratis: 7,
  preco_mensal_centavos: 19700,
  moeda: 'BRL',
  situacao: 'gratis',
  dias_restantes: 7,
};

const no = seletor => document.querySelector(seletor);
const campo = nome => no(`[data-campo="${nome}"]`);
const digitar = async (nome, valor) => {
  const elemento = campo(nome);
  elemento.value = valor;
  elemento.dispatchEvent(new Event('input'));
  await nextTick();
};
const invalido = nome => campo(nome).getAttribute('aria-invalid') === 'true';

const recusa = dados =>
  Object.assign(new Error('422'), {
    response: { status: 422, data: dados },
  });

const montar = async (modelo = UNIVERSAL) => {
  const wrapper = mount(ContratadoModeloPage, {
    attachTo: document.body,
    props: { modelo },
  });
  await flushPromises();
  return wrapper;
};

const abrirFormulario = async wrapper => {
  await wrapper.get('[data-contratar]').trigger('click');
  await flushPromises();
};

const enviar = async () => {
  no('[data-contratar-enviar]').click();
  await flushPromises();
};

const preencher = async () => {
  await digitar('nome_agente', 'Bia');
  await digitar('nome_corretora', 'Corretora Exemplo');
  await digitar('sobre_corretora', 'Corretora em Campinas desde 2010.');
};

describe('ContratadoModeloPage (#3211)', () => {
  beforeEach(() => {
    papel.admin = true;
    router.push.mockClear();
    api.contratar.mockResolvedValue({ data: { id: 42 } });
    api.lista.mockResolvedValue({
      data: {
        modelos: [UNIVERSAL],
        falta_chave_de_ia: false,
        planos: { [UNIVERSAL]: PLANO },
      },
    });
  });

  afterEach(() => {
    document.body.innerHTML = '';
  });

  it('says what the agent does and what it will ask for, before hiring', async () => {
    const wrapper = await montar();
    const texto = wrapper.text();

    expect(wrapper.get('h1').text()).toBe('AGENTS.CONTRATADOS.MODELO.TITULO');
    [
      'MODELO.FAZ.DUVIDAS',
      'MODELO.FAZ.COTA',
      'MODELO.FAZ.ESCOLHE',
      'MODELO.FAZ.PROPOSTA',
      'MODELO.PRECISA.DADOS',
      'MODELO.PRECISA.LOGIN',
      'MODELO.PRECISA.CANAL',
      'MODELO.PRONTO',
    ].forEach(chave => expect(texto).toContain(`AGENTS.CONTRATADOS.${chave}`));
    expect(no('[data-campo]')).toBeNull();
    wrapper.unmount();
  });

  it('opens the three fields with the server limits and the counter on the description', async () => {
    const wrapper = await montar();
    await abrirFormulario(wrapper);

    expect(document.body.textContent).toContain(
      'AGENTS.CONTRATADOS.CONTRATAR.PASSO'
    );
    expect(campo('nome_agente').getAttribute('maxlength')).toBe('120');
    expect(campo('nome_corretora').getAttribute('maxlength')).toBe('120');
    expect(campo('sobre_corretora').getAttribute('maxlength')).toBe('1000');
    expect(no('[data-contador]').textContent).toContain(
      'AGENTS.CONTRATADOS.CONTRATAR.SOBRE.CONTADOR'
    );
    wrapper.unmount();
  });

  it('does not send while the required fields are empty', async () => {
    const wrapper = await montar();
    await abrirFormulario(wrapper);
    await digitar('sobre_corretora', 'Só a apresentação.');
    await enviar();

    expect(api.contratar).not.toHaveBeenCalled();
    expect(invalido('nome_agente')).toBe(true);
    expect(invalido('nome_corretora')).toBe(true);
    expect(invalido('sobre_corretora')).toBe(false);
    const texto = document.body.textContent;
    expect(texto).toContain('AGENTS.CONTRATADOS.CONTRATAR.NOME.ERRO');
    expect(texto).toContain('AGENTS.CONTRATADOS.CONTRATAR.CORRETORA.ERRO');
    wrapper.unmount();
  });

  it('sends the three fields, without spaces at the ends, and the team hours', async () => {
    const wrapper = await montar();
    await abrirFormulario(wrapper);
    await digitar('nome_agente', '  Bia ');
    await digitar('nome_corretora', 'Corretora Exemplo ');
    await digitar('sobre_corretora', ' Corretora em Campinas desde 2010.');
    await enviar();

    expect(api.contratar).toHaveBeenCalledTimes(1);
    expect(api.contratar).toHaveBeenCalledWith(UNIVERSAL, {
      nomeAgente: 'Bia',
      nomeCorretora: 'Corretora Exemplo',
      sobreCorretora: 'Corretora em Campinas desde 2010.',
      horarioEquipe: HORARIO_PADRAO,
      comportamento: 'consultivo',
    });
    expect(HORARIO_PADRAO.filter(dia => !dia.closed_all_day)).toHaveLength(5);
    wrapper.unmount();
  });

  // #3505: o jeito de atender começa em consultivo e vai o que a pessoa marcar.
  it('sends the chosen way of serving', async () => {
    const wrapper = await montar();
    await abrirFormulario(wrapper);
    await preencher();
    const opcoes = document.querySelectorAll(
      '[data-jeito-de-atender] [role="radio"]'
    );
    expect(opcoes).toHaveLength(2);
    expect(opcoes[0].getAttribute('aria-checked')).toBe('true');
    opcoes[1].click();
    await nextTick();
    await enviar();

    expect(api.contratar).toHaveBeenCalledWith(
      UNIVERSAL,
      expect.objectContaining({ comportamento: 'objetivo' })
    );
    wrapper.unmount();
  });

  // #3505: sem nenhum dia marcado, o horário da equipe é recusado aqui mesmo, com o texto embaixo, e nada é enviado.
  it('refuses team hours without any open day, before calling the server', async () => {
    const wrapper = await montar();
    await abrirFormulario(wrapper);
    await preencher();
    const marcados = [
      ...document.querySelectorAll(
        '[data-horario-equipe] [data-dia] input[type="checkbox"]'
      ),
    ].filter(caixa => caixa.checked);
    // Um toque por vez, como a pessoa faz: cada um parte dos dias que o anterior deixou.
    // eslint-disable-next-line no-restricted-syntax
    for (const caixa of marcados) {
      caixa.click();
      // eslint-disable-next-line no-await-in-loop
      await nextTick();
    }
    await enviar();

    expect(api.contratar).not.toHaveBeenCalled();
    const horario = no('[data-horario-equipe]');
    expect(horario.getAttribute('aria-invalid')).toBe('true');
    expect(horario.textContent).toContain(
      'AGENTS.CONTRATADOS.HORARIO.ERRO_SEM_DIA'
    );
    wrapper.unmount();
  });

  it('goes to the new agent with the hired-agent drawer open', async () => {
    const wrapper = await montar();
    await abrirFormulario(wrapper);
    await preencher();
    await enviar();

    expect(router.push).toHaveBeenCalledWith({
      name: 'autonomia_agent_panel',
      params: { agentId: 42 },
      query: { gaveta: 'contratado' },
    });
    wrapper.unmount();
  });

  it('marks only the field the server named in the 422', async () => {
    api.contratar.mockRejectedValue(
      recusa({
        error: 'texto do servidor',
        code: 'marcador',
        campo: 'nome_corretora',
      })
    );
    const wrapper = await montar();
    await abrirFormulario(wrapper);
    await preencher();
    await enviar();

    expect(invalido('nome_corretora')).toBe(true);
    expect(invalido('nome_agente')).toBe(false);
    expect(invalido('sobre_corretora')).toBe(false);
    const descricao = campo('nome_corretora').getAttribute('aria-describedby');
    const erroId = descricao.split(' ')[0];
    expect(document.getElementById(erroId).textContent).toContain(
      'AGENTS.CONTRATADOS.ERRO.MARCADOR'
    );
    expect(no('[data-erro-do-formulario]')).toBeNull();
    expect(router.push).not.toHaveBeenCalled();
    wrapper.unmount();
  });

  it('shows "unavailable" at the top of the form, without marking a field', async () => {
    api.contratar.mockRejectedValue(
      recusa({ error: 'texto do servidor', code: 'indisponivel', campo: null })
    );
    const wrapper = await montar();
    await abrirFormulario(wrapper);
    await preencher();
    await enviar();

    expect(invalido('nome_agente')).toBe(false);
    expect(invalido('nome_corretora')).toBe(false);
    expect(invalido('sobre_corretora')).toBe(false);
    expect(no('[data-erro-do-formulario]').textContent).toContain(
      'AGENTS.CONTRATADOS.ERRO.INDISPONIVEL'
    );
    wrapper.unmount();
  });

  it('says what is missing when the account has no AI key of its own', async () => {
    api.contratar.mockRejectedValue(
      recusa({
        error: 'texto do servidor',
        code: 'sem_chave_de_ia',
        campo: null,
      })
    );
    const wrapper = await montar();
    await abrirFormulario(wrapper);
    await preencher();
    await enviar();

    expect(invalido('nome_agente')).toBe(false);
    expect(no('[data-erro-do-formulario]').textContent).toContain(
      'AGENTS.CONTRATADOS.ERRO.SEM_CHAVE_DE_IA'
    );
    wrapper.unmount();
  });

  describe('account without its own AI key', () => {
    beforeEach(() => {
      api.lista.mockResolvedValue({
        data: {
          modelos: [UNIVERSAL],
          falta_chave_de_ia: true,
          planos: { [UNIVERSAL]: PLANO },
        },
      });
    });

    it('warns before "Contratar", which stays off, and takes the admin to Integrations', async () => {
      const wrapper = await montar();

      const aviso = no('[data-falta-chave-de-ia]');
      expect(aviso.textContent).toContain(
        'AGENTS.CONTRATADOS.MODELO.SEM_CHAVE_DE_IA.TITULO'
      );
      expect(aviso.textContent).toContain(
        'AGENTS.CONTRATADOS.MODELO.SEM_CHAVE_DE_IA.TEXTO'
      );
      expect(no('[data-contratar]').disabled).toBe(true);
      expect(no('[data-contratar-celular]').disabled).toBe(true);
      await abrirFormulario(wrapper);
      expect(no('[data-contratar-enviar]')).toBeNull();

      aviso.querySelector('button').click();
      await flushPromises();
      expect(router.push).toHaveBeenCalledWith({
        name: 'settings_applications',
      });
      wrapper.unmount();
    });

    it('tells whoever is not an admin to warn the admin, with no button', async () => {
      papel.admin = false;
      const wrapper = await montar();

      const aviso = no('[data-falta-chave-de-ia]');
      expect(aviso.textContent).toContain(
        'AGENTS.CONTRATADOS.MODELO.SEM_CHAVE_DE_IA.TEXTO_SEM_ADMIN'
      );
      expect(aviso.querySelector('button')).toBeNull();
      wrapper.unmount();
    });
  });

  it('shows no warning and lets hire when the account has its key', async () => {
    const wrapper = await montar();
    expect(no('[data-falta-chave-de-ia]')).toBeNull();
    expect(no('[data-contratar]').disabled).toBe(false);
    expect(no('[data-contratar-celular]').disabled).toBe(false);
    wrapper.unmount();
  });

  it('says "try again" at the top when the request does not reach the server', async () => {
    api.contratar.mockRejectedValue(new Error('Network Error'));
    const wrapper = await montar();
    await abrirFormulario(wrapper);
    await preencher();
    await enviar();

    expect(no('[data-erro-do-formulario]').textContent).toContain(
      'AGENTS.CONTRATADOS.ERRO.GENERICO'
    );
    expect(invalido('nome_corretora')).toBe(false);
    wrapper.unmount();
  });

  // #3270: o preço e o período grátis vêm do catálogo (`planos`); a cópia real está em planoDoContratado.spec.js.
  it('shows the price line from the catalog, below the hero text', async () => {
    api.lista.mockResolvedValue({
      data: {
        modelos: [UNIVERSAL],
        falta_chave_de_ia: false,
        planos: {
          [UNIVERSAL]: {
            dias_gratis: 7,
            preco_mensal_centavos: 19700,
            moeda: 'BRL',
            situacao: 'gratis',
            dias_restantes: 7,
          },
        },
      },
    });
    const wrapper = await montar();

    expect(wrapper.get('[data-heroi] [data-preco]').text()).toBe(
      'AGENTS.CONTRATADOS.PLANO.PRECO_COM_GRATIS'
    );
    wrapper.unmount();
  });

  it('read ok but without this model plan: same as a failure, with "try again"', async () => {
    api.lista.mockResolvedValue({
      data: { modelos: [UNIVERSAL], falta_chave_de_ia: false, planos: {} },
    });
    const semPlano = await montar();

    expect(semPlano.find('[data-preco]').exists()).toBe(false);
    expect(semPlano.find('[data-preco-carregando]').exists()).toBe(false);
    expect(semPlano.get('[data-heroi] [data-preco-falhou]').text()).toBe(
      'AGENTS.CONTRATADOS.PLANO.PRECO_FALHOU'
    );
    expect(no('[data-contratar]').textContent.trim()).toBe(
      'AGENTS.CONTRATADOS.PLANO.TENTAR'
    );
    semPlano.unmount();
  });

  it('shows a one-line skeleton in place of the price while it reads', async () => {
    api.lista.mockReturnValue(new Promise(() => {}));
    const wrapper = mount(ContratadoModeloPage, {
      attachTo: document.body,
      props: { modelo: UNIVERSAL },
    });
    await nextTick();

    const esqueleto = wrapper.get('[data-heroi] [data-preco-carregando]');
    expect(esqueleto.attributes('role')).toBe('status');
    expect(esqueleto.text()).toBe('AGENTS.CONTRATADOS.PLANO.PRECO_CARREGANDO');
    expect(wrapper.find('[data-preco]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('when the read fails, says the price did not show, and the button reads again', async () => {
    api.lista.mockRejectedValue(new Error('Network Error'));
    const wrapper = await montar();

    const falha = wrapper.get('[data-heroi] [data-preco-falhou]');
    expect(falha.attributes('role')).toBe('alert');
    expect(falha.text()).toBe('AGENTS.CONTRATADOS.PLANO.PRECO_FALHOU');
    expect(wrapper.find('[data-preco-carregando]').exists()).toBe(false);
    expect(wrapper.find('[data-preco]').exists()).toBe(false);
    expect(no('[data-falta-chave-de-ia]')).toBeNull();
    ['[data-contratar]', '[data-contratar-celular]'].forEach(seletor =>
      expect(no(seletor).textContent.trim()).toBe(
        'AGENTS.CONTRATADOS.PLANO.TENTAR'
      )
    );

    // O toque lê o preço de novo, sem abrir o formulário; com ele na tela, o botão volta a oferecer o teste.
    api.lista.mockResolvedValue({
      data: {
        modelos: [UNIVERSAL],
        falta_chave_de_ia: false,
        planos: { [UNIVERSAL]: PLANO },
      },
    });
    await abrirFormulario(wrapper);
    expect(no('[data-contratar-enviar]')).toBeNull();
    expect(wrapper.find('[data-preco-falhou]').exists()).toBe(false);
    expect(no('[data-contratar]').textContent.trim()).toBe(
      'AGENTS.CONTRATADOS.TESTAR.BOTAO'
    );
    wrapper.unmount();
  });

  it('changes the text when the price fails again', async () => {
    api.lista.mockRejectedValue(new Error('Network Error'));
    const wrapper = await montar();
    await abrirFormulario(wrapper);

    expect(wrapper.get('[data-heroi] [data-preco-falhou]').text()).toBe(
      'AGENTS.CONTRATADOS.PLANO.PRECO_FALHOU_DE_NOVO'
    );
    wrapper.unmount();
  });

  it('a model the account does not have: says it is not available, without "try again"', async () => {
    api.lista.mockResolvedValue({
      data: { modelos: [], falta_chave_de_ia: false, planos: {} },
    });
    const wrapper = await montar();

    expect(wrapper.find('[data-contratar]').exists()).toBe(false);
    expect(wrapper.text()).toContain('AGENTS.CONTRATADOS.ERRO.INDISPONIVEL');
    wrapper.unmount();
  });

  // #3947: com dias grátis pela frente, o botão e o formulário falam de teste; sem eles, segue "Contratar".
  const comPlano = extra =>
    api.lista.mockResolvedValue({
      data: {
        modelos: [UNIVERSAL],
        falta_chave_de_ia: false,
        planos: { [UNIVERSAL]: { ...PLANO, ...extra } },
      },
    });
  const rotulo = seletor => no(seletor).textContent.trim();

  it('offers the free trial, not "Contratar", while the free days are ahead', async () => {
    const wrapper = await montar();

    expect(rotulo('[data-contratar]')).toBe('AGENTS.CONTRATADOS.TESTAR.BOTAO');
    expect(rotulo('[data-contratar-celular]')).toBe(
      'AGENTS.CONTRATADOS.TESTAR.BOTAO'
    );
    await abrirFormulario(wrapper);
    expect(document.body.textContent).toContain(
      'AGENTS.CONTRATADOS.TESTAR.TITULO'
    );
    expect(document.body.textContent).not.toContain(
      'AGENTS.CONTRATADOS.CONTRATAR.TITULO'
    );
    expect(rotulo('[data-contratar-enviar]')).toBe(
      'AGENTS.CONTRATADOS.TESTAR.ENVIAR'
    );
    expect(rotulo('[data-nota-antes-de-criar]')).toBe(
      'AGENTS.CONTRATADOS.TESTAR.NOTA'
    );
    wrapper.unmount();
  });

  it('counts the days left once they started, and the form creates the agent', async () => {
    comPlano({ dias_restantes: 3 });
    const wrapper = await montar();

    expect(rotulo('[data-contratar]')).toBe(
      'AGENTS.CONTRATADOS.TESTAR.BOTAO_JA_COMECOU'
    );
    await abrirFormulario(wrapper);
    expect(rotulo('[data-contratar-enviar]')).toBe(
      'AGENTS.CONTRATADOS.TESTAR.CRIAR'
    );
    expect(document.body.textContent).not.toContain(
      'AGENTS.CONTRATADOS.TESTAR.TITULO'
    );
    wrapper.unmount();
  });

  it('says "only today" on the last free day', async () => {
    comPlano({ dias_restantes: 0 });
    const wrapper = await montar();

    expect(rotulo('[data-contratar]')).toBe(
      'AGENTS.CONTRATADOS.TESTAR.BOTAO_ULTIMO_DIA'
    );
    wrapper.unmount();
  });

  it.each([
    ['paused', { situacao: 'pausado', dias_restantes: null }],
    ['paying', { situacao: 'pagando', dias_restantes: null }],
    ['released', { situacao: 'liberado', dias_restantes: null }],
    ['a model without free days', { dias_gratis: 0, dias_restantes: 0 }],
  ])('says "Contratar" when %s', async (_caso, extra) => {
    comPlano(extra);
    const wrapper = await montar();

    expect(rotulo('[data-contratar]')).toBe(
      'AGENTS.CONTRATADOS.MODELO.CONTRATAR'
    );
    expect(rotulo('[data-contratar-celular]')).toBe(
      'AGENTS.CONTRATADOS.MODELO.CONTRATAR'
    );
    await abrirFormulario(wrapper);
    expect(document.body.textContent).toContain(
      'AGENTS.CONTRATADOS.CONTRATAR.TITULO'
    );
    expect(rotulo('[data-contratar-enviar]')).toBe(
      'AGENTS.CONTRATADOS.CONTRATAR.ENVIAR'
    );
    wrapper.unmount();
  });

  it('holds the button while the price reads, so its text does not change on screen', async () => {
    api.lista.mockReturnValue(new Promise(() => {}));
    const wrapper = mount(ContratadoModeloPage, {
      attachTo: document.body,
      props: { modelo: UNIVERSAL },
    });
    await nextTick();

    const botao = no('[data-contratar]');
    expect(botao.getAttribute('aria-busy')).toBe('true');
    expect(botao.textContent).toContain('AGENTS.CONTRATADOS.PLANO.AGUARDE');
    await wrapper.get('[data-contratar]').trigger('click');
    await flushPromises();
    expect(no('[data-contratar-enviar]')).toBeNull();
    wrapper.unmount();
  });

  it('does not offer "Contratar" for a model the screen does not know', async () => {
    const wrapper = await montar('outro_modelo');

    expect(wrapper.find('[data-contratar]').exists()).toBe(false);
    expect(wrapper.text()).toContain('AGENTS.CONTRATADOS.ERRO.INDISPONIVEL');
    wrapper.unmount();
  });
});
