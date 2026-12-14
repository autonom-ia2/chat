import { nextTick } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import AcessoDaCorretoraJustosForm from '../../components/pagina/AcessoDaCorretoraJustosForm.vue';
import ComissaoDaCorretora from '../../components/pagina/ComissaoDaCorretora.vue';

// #3273 (T18) — o passo 2 do Seguro Auto Justos: o ID da corretora na Justos, o CNPJ e a comissão (10% a 25%,
// padrão 10%), no desenho do formulário da Bia. Gravar é só do administrador; quem gerencia sem ser administrador vê o
// estado, sem os campos e sem a comissão. A comissão do acesso conferido se troca por PATCH próprio.
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return { useMapGetter: () => computed(() => false) };
});
const papel = vi.hoisted(() => ({ admin: true }));
vi.mock('dashboard/composables/useAdmin', async () => {
  const { computed } = await import('vue');
  return { useAdmin: () => ({ isAdmin: computed(() => papel.admin) }) };
});
const api = vi.hoisted(() => ({
  conferirAcesso: vi.fn(),
  salvarComissao: vi.fn(),
  acesso: vi.fn(),
}));
vi.mock('dashboard/api/autonomia/contratados', () => ({ default: api }));

const P = 'AGENTS.CONTRATADOS.JUSTOS.ACESSO';
// Dados inventados (o repositório é público): ID fictício e CNPJs claramente falsos, um só de números e um com letras
// (o formato novo da Receita). A tela confere só o tamanho, não o dígito verificador.
const BROKER = '000123';
const CNPJ_COM_PONTOS = '11.111.111/1111-11';
const CNPJ = '11111111111111';
const CNPJ_COM_LETRAS = 'aa.aaa.aaa/aaaa-11';

const OK = {
  seguradora: 'justos',
  login_dica: '00•••23',
  estado: 'ok',
  motivo: null,
  conferido_em: '2026-11-29T12:00:00Z',
  comissao_percentual: 10,
};

const agente = acesso => ({
  id: 9,
  name: 'Duda',
  status: 'draft',
  contratado: {
    modelo: 'seguro_auto_justos',
    nome_agente: 'Duda',
    nome_corretora: 'Corretora Exemplo',
    sobre_corretora: '',
    acesso,
  },
});

const no = seletor => document.querySelector(seletor);
const texto = () => document.body.textContent;
const digitar = async (seletor, valor) => {
  const campo = no(seletor);
  campo.value = valor;
  campo.dispatchEvent(new Event('input'));
  await nextTick();
};
const conferir = async () => {
  no('[data-conferir]').click();
  await flushPromises();
};
const preencher = async () => {
  await digitar('[data-acesso-broker]', ` ${BROKER} `);
  await digitar('[data-acesso-cnpj]', CNPJ_COM_PONTOS);
};
const escolher = async (escolha, valor) => {
  escolha.vm.$emit('update:modelValue', valor);
  escolha.vm.$emit('change', valor);
  await flushPromises();
};

const montar = (acesso = null, props = {}) =>
  mount(AcessoDaCorretoraJustosForm, {
    attachTo: document.body,
    props: {
      agente: agente(acesso),
      nome: 'Duda',
      emConfiguracao: true,
      ...props,
    },
  });

const recusa = dados =>
  Object.assign(new Error('422'), { response: { status: 422, data: dados } });

describe('AcessoDaCorretoraJustosForm (#3273)', () => {
  beforeEach(() => {
    papel.admin = true;
    api.conferirAcesso.mockResolvedValue({ data: OK });
    api.salvarComissao.mockResolvedValue({
      data: { ...OK, comissao_percentual: 15 },
    });
  });

  afterEach(() => {
    document.body.innerHTML = '';
  });

  it('começa vazio logo depois de contratar: aviso de criado, passo 2, os dois campos e a comissão no padrão', () => {
    const wrapper = montar();

    expect(no('[role="dialog"]').textContent).toContain(`${P}.TITULO`);
    expect(no('[data-acesso-criada]').textContent).toContain(`${P}.CRIADA`);
    expect(no('[data-passo]').textContent).toContain(`${P}.PASSO`);
    expect(texto()).toContain(`${P}.EXPLICA`);
    expect(no('[data-acesso-broker]').getAttribute('autocomplete')).toBe('off');
    // CNPJ novo tem letras: o teclado não pode ser só de números.
    expect(no('[data-acesso-cnpj]').getAttribute('inputmode')).toBeNull();
    expect(no('[data-acesso-cnpj]').getAttribute('autocapitalize')).toBe(
      'characters'
    );
    const escolha = wrapper.findComponent(ChoiceSelect);
    expect(escolha.props('modelValue')).toBe(10);
    expect(escolha.props('options').map(opcao => opcao.value)).toEqual([
      10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25,
    ]);
    // A comissão entra no preço: a menor leva a dica de preço mais baixo, a maior a de preço mais alto.
    const comDica = escolha.props('options').filter(opcao => opcao.hint);
    expect(comDica).toEqual([
      expect.objectContaining({ value: 10, hint: `${P}.COMISSAO.MENOR` }),
      expect.objectContaining({ value: 25, hint: `${P}.COMISSAO.MAIOR` }),
    ]);
    expect(escolha.props('variante')).toBe('campo');
    wrapper.unmount();
  });

  it('confere com broker_id, CNPJ e comissão', async () => {
    const wrapper = montar();
    await preencher();
    await escolher(wrapper.findComponent(ChoiceSelect), 18);
    await conferir();

    expect(api.conferirAcesso).toHaveBeenCalledTimes(1);
    expect(api.conferirAcesso).toHaveBeenCalledWith(9, {
      broker_id: BROKER,
      cnpj: CNPJ,
      comissao_percentual: 18,
    });
    expect(no('[data-acesso-conferido]').textContent).toContain(
      `${P}.CONFERIDO.TITULO`
    );
    expect(no('[data-login-dica]').textContent).toContain('00•••23');
    expect(texto()).toContain(`${P}.CNPJ.GUARDADO`);
    expect(texto()).not.toContain(CNPJ);
    expect(no('[data-acesso-broker]')).toBeNull();
    expect(wrapper.emitted('conferido')).toEqual([[OK]]);

    no('[data-ir-para-o-canal]').click();
    await nextTick();
    expect(wrapper.emitted('escolherCanal')).toHaveLength(1);
    wrapper.unmount();
  });

  it('CNPJ vazio mostra erro no campo', async () => {
    const wrapper = montar();
    await digitar('[data-acesso-broker]', BROKER);
    await conferir();

    expect(api.conferirAcesso).not.toHaveBeenCalled();
    const campo = no('[data-acesso-cnpj]');
    expect(campo.getAttribute('aria-invalid')).toBe('true');
    expect(texto()).toContain(`${P}.CNPJ.ERRO`);
    expect(campo.getAttribute('aria-describedby')).toContain('-cnpj-erro');
    expect(document.activeElement).toBe(campo);
    expect(no('[data-acesso-broker]').getAttribute('aria-invalid')).toBe(
      'false'
    );

    await digitar('[data-acesso-cnpj]', '1');
    expect(texto()).not.toContain(`${P}.CNPJ.ERRO`);
    wrapper.unmount();
  });

  it('aceita o CNPJ novo, com letras: manda em maiúsculas, sem pontos, barra e traço', async () => {
    const wrapper = montar();
    await digitar('[data-acesso-broker]', BROKER);
    await digitar('[data-acesso-cnpj]', CNPJ_COM_LETRAS);
    await conferir();

    expect(api.conferirAcesso).toHaveBeenCalledWith(9, {
      broker_id: BROKER,
      cnpj: 'AAAAAAAAAAAA11',
      comissao_percentual: 10,
    });
    wrapper.unmount();
  });

  it('ID vazio e CNPJ sem os 14 números não chamam o servidor', async () => {
    const wrapper = montar();
    await digitar('[data-acesso-cnpj]', '11.111.111/1111');
    await conferir();

    expect(api.conferirAcesso).not.toHaveBeenCalled();
    expect(texto()).toContain(`${P}.BROKER.ERRO`);
    expect(texto()).toContain(`${P}.CNPJ.INCOMPLETO`);
    expect(document.activeElement).toBe(no('[data-acesso-broker]'));
    wrapper.unmount();
  });

  it('o 422 de campo vazio do servidor aparece no campo com o texto dele, sem falar em senha', async () => {
    api.conferirAcesso.mockRejectedValue(
      recusa({ code: 'acesso_incompleto', campo: 'cnpj', error: 'x' })
    );
    const wrapper = montar();
    await preencher();
    await conferir();

    expect(no('[data-acesso-cnpj]').getAttribute('aria-invalid')).toBe('true');
    expect(texto()).toContain(`${P}.CNPJ.ERRO`);
    expect(texto()).not.toContain('AGENTS.CONTRATADOS.ERRO.ACESSO_INCOMPLETO');
    wrapper.unmount();
  });

  it('comissão fora da faixa volta no campo da comissão', async () => {
    api.conferirAcesso.mockRejectedValue(
      recusa({
        code: 'comissao_fora_da_faixa',
        campo: 'comissao_percentual',
        error: 'x',
      })
    );
    const wrapper = montar();
    await preencher();
    await conferir();

    expect(wrapper.findComponent(ChoiceSelect).props('invalid')).toBe(true);
    expect(texto()).toContain('AGENTS.CONTRATADOS.ERRO.COMISSAO_FORA_DA_FAIXA');
    expect(no('[data-acesso-erro]')).toBeNull();
    wrapper.unmount();
  });

  it('comissão é ChoiceSelect, sem <select>', () => {
    const wrapper = montar();
    expect(document.querySelector('select')).toBeNull();
    expect(wrapper.findAllComponents(ChoiceSelect)).toHaveLength(1);
    expect(no('[role="combobox"]')).not.toBeNull();
    wrapper.unmount();

    const conferido = montar(OK);
    expect(document.querySelector('select')).toBeNull();
    expect(conferido.findAllComponents(ChoiceSelect)).toHaveLength(1);
    conferido.unmount();
  });

  it('mostra Conferindo e trava os campos enquanto a Justos responde', async () => {
    let responder;
    api.conferirAcesso.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    const wrapper = montar();
    await preencher();
    no('[data-conferir]').click();
    await nextTick();

    expect(no('[data-acesso-broker]').disabled).toBe(true);
    expect(no('[data-acesso-cnpj]').disabled).toBe(true);
    expect(wrapper.findComponent(ChoiceSelect).props('disabled')).toBe(true);
    expect(texto()).toContain(`${P}.CONFERINDO`);
    no('[data-conferir]').click();
    expect(api.conferirAcesso).toHaveBeenCalledTimes(1);

    responder({ data: OK });
    await flushPromises();
    wrapper.unmount();
  });

  it('recusado mostra o aviso com cadastrar de novo', async () => {
    api.conferirAcesso.mockResolvedValue({
      data: { ...OK, estado: 'recusado', motivo: 'acesso_recusado' },
    });
    const wrapper = montar();
    await preencher();
    await conferir();

    const erro = no('[data-acesso-erro]');
    expect(erro.textContent).toContain(`${P}.RECUSADO.TITULO`);
    expect(erro.textContent).toContain(`${P}.RECUSADO.GARANTIA`);
    // Os campos ficam escritos para a pessoa corrigir, com o anel vermelho até mexer.
    expect(no('[data-acesso-broker]').value).toBe(` ${BROKER} `);
    expect(no('[data-acesso-cnpj]').value).toBe(CNPJ_COM_PONTOS);
    expect(no('[data-acesso-cnpj]').getAttribute('aria-invalid')).toBe('true');
    expect(document.activeElement).toBe(no('[data-acesso-broker]'));
    expect(no('[data-conferir]')).not.toBeNull();
    expect(no('[data-ir-para-o-canal]')).toBeNull();

    // Trocar a comissão não apaga o vermelho do ID e do CNPJ.
    await escolher(wrapper.findComponent(ChoiceSelect), 12);
    expect(no('[data-acesso-cnpj]').getAttribute('aria-invalid')).toBe('true');
    expect(no('[data-acesso-broker]').getAttribute('aria-invalid')).toBe(
      'true'
    );

    await digitar('[data-acesso-cnpj]', CNPJ);
    expect(no('[data-acesso-cnpj]').getAttribute('aria-invalid')).toBe('false');
    wrapper.unmount();

    // Aberto depois, com a recusa gravada: o aviso e os campos vazios para cadastrar de novo.
    const depois = montar(
      { ...OK, estado: 'recusado', motivo: 'acesso_recusado' },
      { emConfiguracao: false }
    );
    expect(no('[data-acesso-erro]').textContent).toContain(
      `${P}.RECUSADO.TITULO`
    );
    expect(no('[data-acesso-broker]').value).toBe('');
    depois.unmount();
  });

  it('a Justos fora do ar diz que nada foi guardado', () => {
    const wrapper = montar({
      ...OK,
      estado: 'nao_conferido',
      motivo: 'indisponivel',
    });
    expect(no('[data-acesso-erro]').textContent).toContain(
      `${P}.INDISPONIVEL.TITULO`
    );
    wrapper.unmount();
  });

  it('quem não administra vê o estado sem campos nem comissão', () => {
    papel.admin = false;
    const vazio = montar(null, { emConfiguracao: false });
    expect(no('[data-so-admin]').textContent).toContain(`${P}.SO_ADMIN`);
    expect(no('[data-acesso-broker]')).toBeNull();
    expect(no('[data-acesso-cnpj]')).toBeNull();
    expect(vazio.findComponent(ChoiceSelect).exists()).toBe(false);
    expect(no('[data-conferir]')).toBeNull();
    vazio.unmount();

    const { comissao_percentual: _, ...semComissao } = OK;
    const conferido = montar(semComissao, { emConfiguracao: false });
    expect(no('[data-acesso-conferido]')).not.toBeNull();
    expect(no('[data-alterar-acesso]')).toBeNull();
    expect(conferido.findComponent(ComissaoDaCorretora).exists()).toBe(false);
    expect(texto()).not.toContain(`${P}.COMISSAO.ROTULO`);
    conferido.unmount();
  });

  it('o administrador troca a comissão do acesso conferido por PATCH, sem conferir de novo', async () => {
    const wrapper = montar(OK, { emConfiguracao: false });
    const comissao = wrapper.findComponent(ComissaoDaCorretora);
    expect(comissao.exists()).toBe(true);

    await escolher(comissao.findComponent(ChoiceSelect), 15);

    expect(api.salvarComissao).toHaveBeenCalledWith(9, 15);
    expect(api.conferirAcesso).not.toHaveBeenCalled();
    expect(no('[data-comissao-status]').textContent).toContain(
      `${P}.COMISSAO.SALVA`
    );
    wrapper.unmount();
  });

  it('a comissão recusada volta para a gravada e mostra o motivo', async () => {
    api.salvarComissao.mockRejectedValue(
      recusa({
        code: 'acesso_pendente',
        campo: 'comissao_percentual',
        error: 'x',
      })
    );
    const wrapper = montar(OK, { emConfiguracao: false });
    const escolha = wrapper
      .findComponent(ComissaoDaCorretora)
      .findComponent(ChoiceSelect);

    await escolher(escolha, 20);

    expect(escolha.props('modelValue')).toBe(10);
    expect(texto()).toContain('AGENTS.CONTRATADOS.ERRO.ACESSO_PENDENTE');
    wrapper.unmount();
  });

  it('Alterar abre os campos vazios, com a comissão gravada já escolhida', async () => {
    const wrapper = montar(
      { ...OK, comissao_percentual: 22 },
      { emConfiguracao: false }
    );
    no('[data-alterar-acesso]').click();
    await flushPromises();

    expect(no('[data-acesso-broker]').value).toBe('');
    expect(document.activeElement).toBe(no('[data-acesso-broker]'));
    expect(wrapper.findComponent(ChoiceSelect).props('modelValue')).toBe(22);
    wrapper.unmount();
  });

  it('dados novos recusados não apagam o acesso conferido: aviso de que o de antes continua, e Cancelar volta', async () => {
    api.conferirAcesso.mockResolvedValue({
      data: {
        ...OK,
        estado: 'recusado',
        motivo: 'acesso_recusado',
        login_dica: '99•••99',
        comissao_percentual: undefined,
      },
    });
    const wrapper = montar(
      { ...OK, comissao_percentual: 18 },
      { emConfiguracao: false }
    );
    no('[data-alterar-acesso]').click();
    await flushPromises();
    await preencher();
    await conferir();

    const erro = no('[data-acesso-erro]');
    expect(erro.textContent).toContain(`${P}.RECUSADO.TITULO`);
    expect(erro.textContent).toContain(`${P}.RECUSADO.GARANTIA_COM_ANTERIOR`);
    expect(wrapper.emitted('conferido')).toBeUndefined();
    expect(no('[data-acesso-cnpj]').value).toBe(CNPJ_COM_PONTOS);

    no('[data-cancelar-alteracao]').click();
    await flushPromises();
    expect(no('[data-acesso-erro]')).toBeNull();
    expect(no('[data-login-dica]').textContent).toContain('00•••23');
    expect(wrapper.findComponent(ComissaoDaCorretora).props('percentual')).toBe(
      18
    );
    wrapper.unmount();
  });

  it('Cancelar só aparece ao alterar um acesso já conferido', async () => {
    const vazio = montar();
    expect(no('[data-cancelar-alteracao]')).toBeNull();
    vazio.unmount();

    const conferido = montar(OK, { emConfiguracao: false });
    expect(no('[data-cancelar-alteracao]')).toBeNull();
    no('[data-alterar-acesso]').click();
    await flushPromises();
    expect(no('[data-cancelar-alteracao]').textContent).toContain(
      `${P}.CANCELAR`
    );
    conferido.unmount();
  });

  it('comissão sem resposta do servidor relê o acesso e mostra a guardada, sem voltar em silêncio', async () => {
    api.salvarComissao.mockRejectedValue(new Error('Network Error'));
    api.acesso.mockResolvedValue({ data: { ...OK, comissao_percentual: 20 } });
    const wrapper = montar(OK, { emConfiguracao: false });
    const escolha = wrapper
      .findComponent(ComissaoDaCorretora)
      .findComponent(ChoiceSelect);

    await escolher(escolha, 20);

    expect(api.acesso).toHaveBeenCalledWith(9);
    expect(escolha.props('modelValue')).toBe(20);
    expect(texto()).toContain(`${P}.COMISSAO.NAO_CONFIRMOU`);
    wrapper.unmount();
  });

  it('comissão sem resposta e sem releitura avisa para conferir, sem fingir que voltou', async () => {
    api.salvarComissao.mockRejectedValue(new Error('Network Error'));
    api.acesso.mockRejectedValue(new Error('Network Error'));
    const wrapper = montar(OK, { emConfiguracao: false });
    const escolha = wrapper
      .findComponent(ComissaoDaCorretora)
      .findComponent(ChoiceSelect);

    await escolher(escolha, 24);

    expect(escolha.props('modelValue')).toBe(24);
    expect(texto()).toContain(`${P}.COMISSAO.CONFIRA`);
    wrapper.unmount();
  });
});
