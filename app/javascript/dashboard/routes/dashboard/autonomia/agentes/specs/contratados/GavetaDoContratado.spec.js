import { nextTick } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import GavetaDoContratado from '../../components/pagina/GavetaDoContratado.vue';
import ContratadoNaPagina from '../../components/pagina/ContratadoNaPagina.vue';
import {
  diasDaEquipe,
  horarioParaOServidor,
} from '../../utils/horarioDaEquipe';

// #3211 (Tarefa 28) — a gaveta do contratado (o acesso, o jeito de falar ou o horário) e o bloco do acesso da página.
// #3505: o nome, a corretora e o jeito estão no bloco "Nome e jeito de falar" e o horário em "Quando passa para a
// equipe" (PaginaBlocos.spec).
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return { useMapGetter: () => computed(() => false) };
});
const papel = vi.hoisted(() => ({ admin: true }));
vi.mock('dashboard/composables/useAdmin', async () => {
  const { computed } = await import('vue');
  return { useAdmin: () => ({ isAdmin: computed(() => papel.admin) }) };
});
const alerta = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables', () => ({ useAlert: alerta }));
const api = vi.hoisted(() => ({
  salvarDados: vi.fn(),
  conferirAcesso: vi.fn(),
}));
vi.mock('dashboard/api/autonomia/contratados', () => ({ default: api }));

const OK = {
  seguradora: 'universal',
  login_dica: 'co•••lo',
  estado: 'ok',
  motivo: null,
  conferido_em: '2026-11-25T12:00:00Z',
};
const agente = (acesso = OK, extra = {}) => ({
  id: 9,
  name: 'Bia',
  status: 'active',
  enabled: true,
  contratado: {
    modelo: 'seguro_viagem_universal',
    nome_agente: 'Bia',
    nome_corretora: 'Corretora Exemplo',
    sobre_corretora: 'Corretora em Campinas desde 2010.',
    acesso,
  },
  ...extra,
});

const no = seletor => document.querySelector(seletor);
const digitar = async (seletor, valor) => {
  const campo = no(seletor);
  campo.value = valor;
  campo.dispatchEvent(new Event('input'));
  await nextTick();
};

const montarGaveta = props =>
  mount(GavetaDoContratado, {
    attachTo: document.body,
    props: { agente: agente(), nome: 'Bia', parte: 'falar', ...props },
  });

describe('GavetaDoContratado (#3211)', () => {
  beforeEach(() => {
    papel.admin = true;
    api.salvarDados.mockResolvedValue({ data: agente() });
  });

  afterEach(() => {
    document.body.innerHTML = '';
  });

  it('opens the access step by default', () => {
    const wrapper = montarGaveta({ parte: 'acesso' });
    expect(no('[role="dialog"]').textContent).toContain(
      'AGENTS.CONTRATADOS.ACESSO.TITULO'
    );
    expect(no('[data-acesso-conferido]')).not.toBeNull();
    wrapper.unmount();
  });

  // #3505: "Nome e jeito de falar" abre uma gaveta só, com o nome do agente, a corretora e o jeito.
  it('opens the name, the brokerage and the way of serving in one drawer, with a single "Salvar" button', async () => {
    const wrapper = montarGaveta();
    const gaveta = no('[role="dialog"]');

    expect(gaveta.textContent).toContain(
      'AGENTS.JORNADA.PAGINA.BLOCO_JEITO.TITULO'
    );
    expect(no('[data-campo="nome_agente"]').value).toBe('Bia');
    expect(no('[data-campo="nome_corretora"]').value).toBe('Corretora Exemplo');
    expect(no('[data-jeito-de-atender]')).not.toBeNull();
    // O horário não aparece nem vai: o contratado de antes não ganha um horário que ninguém escolheu.
    expect(no('[data-horario-equipe]')).toBeNull();
    const botoes = [...gaveta.querySelectorAll('footer button')];
    expect(botoes).toHaveLength(1);
    expect(botoes[0].textContent).toContain(
      'AGENTS.CONTRATADOS.CORRETORA.SALVAR'
    );
    expect(botoes[0].className).toContain('w-full');
    expect(botoes[0].className).toContain('min-h-14');
    wrapper.unmount();
  });

  it('sends the name, the brokerage and the way of serving, and tells the page', async () => {
    const wrapper = montarGaveta();
    await digitar('[data-campo="nome_agente"]', 'Luna');
    await digitar('[data-campo="nome_corretora"]', 'Corretora Nova');
    no('[data-salvar-corretora]').click();
    await flushPromises();

    expect(api.salvarDados).toHaveBeenCalledWith(9, {
      nomeAgente: 'Luna',
      nomeCorretora: 'Corretora Nova',
      sobreCorretora: 'Corretora em Campinas desde 2010.',
      comportamento: 'consultivo',
    });
    // O aviso usa o nome que acabou de ser salvo.
    expect(alerta).toHaveBeenCalledWith(
      'AGENTS.CONTRATADOS.PAGINA.FALAR_FEITO'
    );
    expect(wrapper.emitted('atualizado')).toHaveLength(1);
    expect(wrapper.emitted('fechar')).toHaveLength(1);
    wrapper.unmount();
  });

  it('does not save without the agent name', async () => {
    const wrapper = montarGaveta();
    await digitar('[data-campo="nome_agente"]', '  ');
    no('[data-salvar-corretora]').click();
    await flushPromises();

    expect(api.salvarDados).not.toHaveBeenCalled();
    expect(no('[data-campo="nome_agente"]').getAttribute('aria-invalid')).toBe(
      'true'
    );
    wrapper.unmount();
  });

  // #3505: a gaveta do horário abre com o guardado e manda o horário com os dados da corretora como estão.
  it('opens the team hours drawer with the stored hours and sends them with the brokerage as it is', async () => {
    const sabado = horarioParaOServidor(
      diasDaEquipe().map(dia => ({ ...dia, ligado: dia.dia === 6 }))
    );
    const wrapper = montarGaveta({
      parte: 'horario',
      agente: {
        ...agente(),
        contratado: { ...agente().contratado, horario_equipe: sabado },
      },
    });
    expect(no('[role="dialog"]').textContent).toContain(
      'AGENTS.CONTRATADOS.HORARIO.ROTULO'
    );
    expect(no('[data-campo="nome_corretora"]')).toBeNull();
    no('[data-salvar-corretora]').click();
    await flushPromises();

    expect(api.salvarDados).toHaveBeenCalledWith(9, {
      nomeAgente: 'Bia',
      nomeCorretora: 'Corretora Exemplo',
      sobreCorretora: 'Corretora em Campinas desde 2010.',
      horarioEquipe: sabado,
    });
    expect(alerta).toHaveBeenCalledWith('AGENTS.CONTRATADOS.HORARIO.FEITO');
    wrapper.unmount();
  });

  // #3505: o contratado de antes, sem horário, abre a gaveta do horário com o padrão para escolher.
  it('opens the team hours drawer with the default for an agent without hours', async () => {
    const wrapper = montarGaveta({ parte: 'horario' });
    no('[data-salvar-corretora]').click();
    await flushPromises();

    expect(api.salvarDados).toHaveBeenCalledWith(
      9,
      expect.objectContaining({
        horarioEquipe: horarioParaOServidor(diasDaEquipe()),
      })
    );
    wrapper.unmount();
  });

  // #3505: o jeito de atender começa no guardado (ou no padrão) e manda a escolha.
  it('changes the way of serving', async () => {
    const wrapper = montarGaveta();
    const opcoes = document.querySelectorAll(
      '[data-jeito-de-atender] [role="radio"]'
    );
    expect(opcoes[0].getAttribute('aria-checked')).toBe('true');
    opcoes[1].click();
    await nextTick();
    no('[data-salvar-corretora]').click();
    await flushPromises();

    expect(api.salvarDados).toHaveBeenCalledWith(9, {
      nomeAgente: 'Bia',
      nomeCorretora: 'Corretora Exemplo',
      sobreCorretora: 'Corretora em Campinas desde 2010.',
      comportamento: 'objetivo',
    });
    expect(alerta).toHaveBeenCalledWith(
      'AGENTS.CONTRATADOS.PAGINA.FALAR_FEITO'
    );
    wrapper.unmount();
  });

  it('shows the server refusal of the team hours under them', async () => {
    api.salvarDados.mockRejectedValue(
      Object.assign(new Error('422'), {
        response: {
          status: 422,
          data: { error: 'x', code: 'horario_equipe', campo: 'horario_equipe' },
        },
      })
    );
    const wrapper = montarGaveta({ parte: 'horario' });
    no('[data-salvar-corretora]').click();
    await flushPromises();

    const horario = no('[data-horario-equipe]');
    expect(horario.getAttribute('aria-invalid')).toBe('true');
    // A tela não vê problema nos dias: o texto geral, sem apontar um dia vermelho que não existe.
    expect(horario.textContent).toContain('AGENTS.CONTRATADOS.HORARIO.ERRO');
    expect(horario.textContent).not.toContain('ERRO_HORAS');
    expect(wrapper.emitted('fechar')).toBeUndefined();
    wrapper.unmount();
  });

  it('marks the field the server refused and keeps the drawer open', async () => {
    api.salvarDados.mockRejectedValue(
      Object.assign(new Error('422'), {
        response: {
          status: 422,
          data: { error: 'x', code: 'marcador', campo: 'nome_corretora' },
        },
      })
    );
    const wrapper = montarGaveta();
    no('[data-salvar-corretora]').click();
    await flushPromises();

    expect(
      no('[data-campo="nome_corretora"]').getAttribute('aria-invalid')
    ).toBe('true');
    expect(document.body.textContent).toContain(
      'AGENTS.CONTRATADOS.ERRO.MARCADOR'
    );
    expect(wrapper.emitted('fechar')).toBeUndefined();
    wrapper.unmount();
  });

  // A gaveta do horário não mostra o nome do agente: a recusa dele não pode sumir sem mensagem.
  it('shows at the top a refusal of a field this drawer does not show', async () => {
    api.salvarDados.mockRejectedValue(
      Object.assign(new Error('422'), {
        response: {
          status: 422,
          data: { error: 'x', code: 'nome_agente', campo: 'nome_agente' },
        },
      })
    );
    const wrapper = montarGaveta({ parte: 'horario' });
    no('[data-salvar-corretora]').click();
    await flushPromises();

    expect(no('[data-erro-do-formulario]').textContent).toContain(
      'AGENTS.CONTRATADOS.ERRO.NOME_AGENTE'
    );
    expect(no('[data-campo="nome_agente"]')).toBeNull();
    expect(wrapper.emitted('fechar')).toBeUndefined();
    wrapper.unmount();
  });
});

describe('ContratadoNaPagina (#3211)', () => {
  beforeEach(() => {
    papel.admin = true;
  });

  const montarBloco = props =>
    mount(ContratadoNaPagina, {
      props: { agente: agente(), nome: 'Bia', podeGerenciar: true, ...props },
    });

  // #3505: o bloco fica só com o acesso; a corretora, o jeito e o horário estão nos blocos da página.
  it('lists what the agent does and the checked access, without the brokerage rows', async () => {
    const wrapper = montarBloco();

    expect(wrapper.text()).toContain('AGENTS.CONTRATADOS.PAGINA.FAZ_TITULO');
    expect(wrapper.findAll('[data-faz] li')).toHaveLength(4);
    const bloco = wrapper.get('[data-acesso-do-contratado]');
    expect(bloco.text()).toContain('AGENTS.CONTRATADOS.PAGINA.ACESSO_TITULO');
    expect(bloco.text()).toContain('AGENTS.CONTRATADOS.PAGINA.CONFERIDO');
    expect(bloco.text()).not.toContain('Corretora Exemplo');
    expect(wrapper.find('[data-horario-da-equipe]').exists()).toBe(false);
    expect(wrapper.find('[data-jeito-de-atender]').exists()).toBe(false);
    expect(wrapper.find('[data-aviso-recusado]').exists()).toBe(false);

    await wrapper.get('[data-alterar-acesso-pagina]').trigger('click');
    expect(wrapper.emitted('alterarAcesso')).toHaveLength(1);
  });

  it('warns on the page when Universal refused the access later, with "Cadastrar a senha nova"', async () => {
    const wrapper = montarBloco({
      agente: agente({ ...OK, estado: 'recusado', motivo: 'acesso_recusado' }),
    });

    const aviso = wrapper.get('[data-aviso-recusado]');
    expect(aviso.text()).toContain(
      'AGENTS.CONTRATADOS.PAGINA.AVISO_RECUSADO.TITULO'
    );
    expect(aviso.text()).toContain(
      'AGENTS.CONTRATADOS.PAGINA.AVISO_RECUSADO.GARANTIA'
    );
    expect(wrapper.get('[data-acesso-do-contratado]').text()).toContain(
      'AGENTS.CONTRATADOS.PAGINA.RECUSADO'
    );
    await aviso.get('button').trigger('click');
    expect(aviso.get('button').text()).toContain(
      'AGENTS.CONTRATADOS.PAGINA.AVISO_RECUSADO.ACAO'
    );
    expect(wrapper.emitted('alterarAcesso')).toHaveLength(1);
  });

  it('says it is answering on the channel right after the last step', () => {
    const wrapper = montarBloco({ atendendoNo: 'WhatsApp Vendas' });
    expect(wrapper.get('[data-contratado-atendendo]').text()).toContain(
      'AGENTS.CONTRATADOS.PAGINA.ATENDENDO'
    );
  });

  // #3505: o botão do recusado diz o mesmo que o aviso; quem só vê lê quem resolve.
  it('names the refused access button like the warning', () => {
    const wrapper = montarBloco({
      agente: agente({ ...OK, estado: 'recusado', motivo: 'acesso_recusado' }),
    });
    expect(wrapper.get('[data-alterar-acesso-pagina]').text()).toContain(
      'AGENTS.CONTRATADOS.PAGINA.AVISO_RECUSADO.ACAO'
    );
  });

  it('tells whoever only views who fixes a refused access', () => {
    papel.admin = false;
    const wrapper = montarBloco({
      podeGerenciar: false,
      agente: agente({ ...OK, estado: 'recusado', motivo: 'acesso_recusado' }),
    });
    // O aviso de cima já diz quem resolve; o cartão não repete.
    expect(wrapper.get('[data-aviso-recusado]').text()).toContain(
      'AGENTS.CONTRATADOS.PAGINA.AVISO_RECUSADO.GARANTIA_SEM_ACESSO'
    );
    expect(wrapper.find('[data-so-admin-pagina]').exists()).toBe(false);
    const semConferir = montarBloco({
      podeGerenciar: false,
      agente: agente(null),
    });
    expect(semConferir.get('[data-so-admin-pagina]').text()).toContain(
      'AGENTS.CONTRATADOS.ACESSO.SO_ADMIN'
    );
    const conferido = montarBloco({ podeGerenciar: false });
    expect(conferido.find('[data-so-admin-pagina]').exists()).toBe(false);
  });

  it('has no button for whoever only views', () => {
    const wrapper = montarBloco({
      podeGerenciar: false,
      agente: agente({ ...OK, estado: 'recusado', motivo: 'acesso_recusado' }),
    });
    expect(wrapper.find('button').exists()).toBe(false);
    expect(wrapper.get('[data-aviso-recusado]').text()).toContain(
      'AGENTS.CONTRATADOS.PAGINA.AVISO_RECUSADO.TITULO'
    );
  });

  // O acesso ao portal é só do administrador: quem gerencia sem ser administrador não abre uma gaveta sem saída.
  it('keeps the access buttons for administrators only', () => {
    papel.admin = false;
    const wrapper = montarBloco({
      agente: agente({ ...OK, estado: 'recusado', motivo: 'acesso_recusado' }),
    });

    expect(wrapper.find('[data-alterar-acesso-pagina]').exists()).toBe(false);
    expect(wrapper.get('[data-aviso-recusado]').find('button').exists()).toBe(
      false
    );
    expect(wrapper.get('[data-aviso-recusado]').text()).toContain(
      'AGENTS.CONTRATADOS.PAGINA.AVISO_RECUSADO.GARANTIA_SEM_ACESSO'
    );
  });

  it('says the access is still missing before the first check, and the button adds it', () => {
    const wrapper = montarBloco({ agente: agente(null) });
    expect(wrapper.get('[data-acesso-do-contratado]').text()).toContain(
      'AGENTS.CONTRATADOS.PAGINA.NAO_CONFERIDO'
    );
    const botao = wrapper.get('[data-alterar-acesso-pagina]');
    expect(botao.text()).toContain('AGENTS.CONTRATADOS.PAGINA.CADASTRAR');
    expect(botao.attributes('aria-label')).toBe(
      'AGENTS.CONTRATADOS.PAGINA.CADASTRAR_ACESSO_ARIA'
    );
  });

  it('says "Alterar" once a login was stored', () => {
    const botao = montarBloco().get('[data-alterar-acesso-pagina]');
    expect(botao.text()).toContain('AGENTS.CONTRATADOS.PAGINA.ALTERAR');
    expect(botao.text()).not.toContain('CADASTRAR');
  });
});
