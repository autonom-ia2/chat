import { nextTick } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import GavetaDoContratado from '../../components/pagina/GavetaDoContratado.vue';
import ContratadoNaPagina from '../../components/pagina/ContratadoNaPagina.vue';
import {
  diasDaEquipe,
  horarioParaOServidor,
} from '../../utils/horarioDaEquipe';

// #3211 (Tarefa 28) — a gaveta do contratado (o acesso ou os dados da corretora) e o bloco "Corretora e acesso" da
// página (mockup aprovado, estados 13 a 16).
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
    props: { agente: agente(), nome: 'Bia', parte: 'corretora', ...props },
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

  it('changes only the brokerage, with a single "Salvar" button', async () => {
    const wrapper = montarGaveta();
    const gaveta = no('[role="dialog"]');

    expect(gaveta.textContent).toContain('AGENTS.CONTRATADOS.CORRETORA.TITULO');
    expect(no('[data-campo="nome_agente"]')).toBeNull();
    expect(no('[data-campo="nome_corretora"]').value).toBe('Corretora Exemplo');
    const botoes = [...gaveta.querySelectorAll('footer button')];
    expect(botoes).toHaveLength(1);
    expect(botoes[0].textContent).toContain(
      'AGENTS.CONTRATADOS.CORRETORA.SALVAR'
    );
    expect(botoes[0].className).toContain('w-full');
    expect(botoes[0].className).toContain('min-h-14');
    wrapper.unmount();
  });

  // O servidor confere as três chaves juntas (a ausente vira nil e é recusada): o nome do agente vai como está.
  it('sends the three fields, with the agent name as it is, and tells the page', async () => {
    const wrapper = montarGaveta();
    await digitar('[data-campo="nome_corretora"]', 'Corretora Nova');
    no('[data-salvar-corretora]').click();
    await flushPromises();

    expect(api.salvarDados).toHaveBeenCalledWith(9, {
      nomeAgente: 'Bia',
      nomeCorretora: 'Corretora Nova',
      sobreCorretora: 'Corretora em Campinas desde 2010.',
    });
    // #3505: a gaveta da corretora não mostra nem manda o horário e o jeito: o contratado de antes não ganha um horário
    // que ninguém escolheu.
    expect(no('[data-horario-equipe]')).toBeNull();
    expect(no('[data-jeito-de-atender]')).toBeNull();
    expect(alerta).toHaveBeenCalledWith('AGENTS.CONTRATADOS.CORRETORA.FEITO');
    expect(wrapper.emitted('atualizado')).toHaveLength(1);
    expect(wrapper.emitted('fechar')).toHaveLength(1);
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

  // #3505: a gaveta do jeito de atender começa no guardado (ou no padrão) e manda a escolha.
  it('changes the way of serving in its own drawer', async () => {
    const wrapper = montarGaveta({ parte: 'jeito' });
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
    expect(alerta).toHaveBeenCalledWith('AGENTS.CONTRATADOS.JEITO.FEITO');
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

  // O nome do agente não aparece nesta gaveta: a recusa dele não pode sumir sem mensagem.
  it('shows at the top a refusal of a field this drawer does not show', async () => {
    api.salvarDados.mockRejectedValue(
      Object.assign(new Error('422'), {
        response: {
          status: 422,
          data: { error: 'x', code: 'nome_agente', campo: 'nome_agente' },
        },
      })
    );
    const wrapper = montarGaveta();
    no('[data-salvar-corretora]').click();
    await flushPromises();

    expect(no('[data-erro-do-formulario]').textContent).toContain(
      'AGENTS.CONTRATADOS.ERRO.NOME_AGENTE'
    );
    expect(
      no('[data-campo="nome_corretora"]').getAttribute('aria-invalid')
    ).toBe('false');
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

  it('lists what the agent does and the brokerage with the checked access', async () => {
    const wrapper = montarBloco();

    expect(wrapper.text()).toContain('AGENTS.CONTRATADOS.PAGINA.FAZ_TITULO');
    expect(wrapper.findAll('[data-faz] li')).toHaveLength(4);
    const bloco = wrapper.get('[data-corretora-e-acesso]');
    expect(bloco.text()).toContain('Corretora Exemplo');
    expect(bloco.text()).toContain('AGENTS.CONTRATADOS.PAGINA.CONFERIDO');
    expect(wrapper.find('[data-aviso-recusado]').exists()).toBe(false);

    await wrapper.get('[data-alterar-corretora]').trigger('click');
    await wrapper.get('[data-alterar-acesso-pagina]').trigger('click');
    expect(wrapper.emitted('alterarCorretora')).toHaveLength(1);
    expect(wrapper.emitted('alterarAcesso')).toHaveLength(1);
  });

  // #3505: o contratado de antes não tem horário da equipe: a linha diz o que isso muda e "Informar" abre a gaveta.
  it('shows the team hours, or "not set" with what it changes', async () => {
    const semHorario = montarBloco();
    const linha = semHorario.get('[data-horario-da-equipe]');
    expect(linha.text()).toContain(
      'AGENTS.CONTRATADOS.PAGINA.HORARIO_NAO_INFORMADO'
    );
    expect(linha.text()).toContain('AGENTS.CONTRATADOS.PAGINA.HORARIO_SEM');
    await semHorario.get('[data-alterar-horario]').trigger('click');
    expect(semHorario.emitted('alterarHorario')).toHaveLength(1);
    expect(semHorario.emitted('alterarCorretora')).toBeUndefined();

    const comHorario = montarBloco({
      agente: {
        ...agente(),
        contratado: {
          ...agente().contratado,
          horario_equipe: horarioParaOServidor(diasDaEquipe()),
        },
      },
    });
    expect(comHorario.get('[data-horario-da-equipe]').text()).toContain(
      'AGENTS.CONTRATADOS.HORARIO.GRUPO'
    );
    expect(comHorario.get('[data-alterar-horario]').text()).toContain(
      'AGENTS.CONTRATADOS.PAGINA.ALTERAR'
    );
  });

  // #3505: o jeito de atender, com o padrão para o contratado de antes, e "Alterar" abre a gaveta dele.
  it('shows the way of serving and opens its drawer', async () => {
    const wrapper = montarBloco();
    const linha = wrapper.get('[data-jeito-de-atender]');
    expect(linha.text()).toContain('AGENTS.CONTRATADOS.JEITO.CONSULTIVO');
    await wrapper.get('[data-alterar-jeito]').trigger('click');
    expect(wrapper.emitted('alterarJeito')).toHaveLength(1);

    const objetivo = montarBloco({
      agente: {
        ...agente(),
        contratado: { ...agente().contratado, comportamento: 'objetivo' },
      },
    });
    expect(objetivo.get('[data-jeito-de-atender]').text()).toContain(
      'AGENTS.CONTRATADOS.JEITO.OBJETIVO'
    );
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
    expect(wrapper.get('[data-corretora-e-acesso]').text()).toContain(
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
    expect(wrapper.get('[data-so-admin-pagina]').text()).toContain(
      'AGENTS.CONTRATADOS.ACESSO.SO_ADMIN'
    );
    expect(wrapper.find('[data-alterar-corretora]').exists()).toBe(true);
  });

  it('says the access is still missing before the first check, and the button adds it', () => {
    const wrapper = montarBloco({ agente: agente(null) });
    expect(wrapper.get('[data-corretora-e-acesso]').text()).toContain(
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
