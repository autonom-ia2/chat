import { ref } from 'vue';
import { enableAutoUnmount, mount, flushPromises } from '@vue/test-utils';
import { useAlert } from 'dashboard/composables';
import AutonomiaGuideAPI from 'dashboard/api/autonomiaGuide';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import GuideMemoria from '../GuideMemoria.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key, locale: ref('pt_BR') }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/autonomiaGuide', () => ({
  default: {
    memorias: vi.fn(),
    corrigirMemoria: vi.fn(),
    apagarMemoria: vi.fn(),
    desfazerMemoria: vi.fn(),
  },
}));

// #933 — "O que eu sei": o que o Guia lembra da pessoa e da corretora, com
// corrigir no lugar e apagar com um toque, com Desfazer.
const montar = (props = {}) =>
  mount(GuideMemoria, {
    props,
    attachTo: document.body,
    global: {
      mocks: {
        $t: (key, valores) =>
          valores ? `${key}:${JSON.stringify(valores)}` : key,
      },
      stubs: {
        TextArea: {
          props: ['modelValue', 'label'],
          emits: ['update:modelValue'],
          template:
            '<textarea data-rascunho :aria-label="label" :value="modelValue" @input="$emit(\'update:modelValue\', $event.target.value)" />',
        },
        Button: {
          props: ['label', 'ariaLabel', 'disabled'],
          emits: ['click'],
          template:
            '<button :aria-label="ariaLabel" :disabled="disabled" v-bind="$attrs" @click="$emit(\'click\')">{{ label }}</button>',
        },
      },
    },
  });

const resposta = (extra = {}) => ({
  data: {
    pessoais: [{ id: 3, texto: 'Prefere respostas curtas' }],
    corretora: [
      { id: 7, texto: 'Funil do Zé = funil Comercial', autor: 'Ana' },
    ],
    pode_editar_corretora: true,
    limites: { pessoais: 12, corretora: 20 },
    ...extra,
  },
});

const botao = (wrapper, texto) =>
  wrapper.findAll('button').find(item => item.text() === texto);

describe('GuideMemoria', () => {
  // A tela ouve o emissor da página: a de um teste não pode responder ao outro.
  enableAutoUnmount(afterEach);
  afterEach(() => {
    vi.clearAllMocks();
  });

  it('mostra as duas seções com o que o Guia lembra', async () => {
    AutonomiaGuideAPI.memorias.mockResolvedValue(resposta());
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.find('[data-secao="pessoais"]').text()).toContain(
      'Prefere respostas curtas'
    );
    const corretora = wrapper.find('[data-secao="corretora"]');
    expect(corretora.text()).toContain('Funil do Zé = funil Comercial');
    expect(corretora.text()).toContain('AUTONOMIA_GUIDE.MEMORY.TAUGHT_BY');
    expect(
      wrapper.findAll('[aria-label^="AUTONOMIA_GUIDE.MEMORY.EDIT_NAMED"]')
    ).toHaveLength(2);
  });

  it('vazio ensina a primeira frase, e tocar num exemplo manda para o Guia', async () => {
    AutonomiaGuideAPI.memorias.mockResolvedValue(
      resposta({ pessoais: [], corretora: [] })
    );
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.findAll('[data-vazio]')).toHaveLength(2);
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.MEMORY.EMPTY_TEXT');

    await wrapper.find('[data-exemplo]').trigger('click');
    expect(wrapper.emitted('perguntar')).toEqual([
      ['AUTONOMIA_GUIDE.MEMORY.EXAMPLE_YOU_1'],
    ]);
  });

  it('quem não administra vê as da corretora sem os botões, e sabe quem pode mudar', async () => {
    AutonomiaGuideAPI.memorias.mockResolvedValue(
      resposta({ pode_editar_corretora: false })
    );
    const wrapper = montar();
    await flushPromises();

    const corretora = wrapper.find('[data-secao="corretora"]');
    expect(corretora.findAll('[aria-label]')).toHaveLength(0);
    expect(corretora.find('[data-so-admin]').exists()).toBe(true);
    expect(wrapper.find('[data-secao="pessoais"] [aria-label]').exists()).toBe(
      true
    );
  });

  it('corrige no lugar e salva', async () => {
    AutonomiaGuideAPI.memorias.mockResolvedValue(resposta());
    AutonomiaGuideAPI.corrigirMemoria.mockResolvedValue({
      data: { id: 3, texto: 'Prefere tópicos' },
    });
    const wrapper = montar();
    await flushPromises();

    await wrapper
      .find('[aria-label^="AUTONOMIA_GUIDE.MEMORY.EDIT_NAMED"]')
      .trigger('click');
    await wrapper.find('[data-rascunho]').setValue('Prefere tópicos');
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(AutonomiaGuideAPI.corrigirMemoria).toHaveBeenCalledWith(
      3,
      'Prefere tópicos'
    );
    expect(wrapper.find('[data-rascunho]').exists()).toBe(false);
    expect(wrapper.find('[data-secao="pessoais"]').text()).toContain(
      'Prefere tópicos'
    );
    expect(useAlert).toHaveBeenCalledWith('AUTONOMIA_GUIDE.MEMORY.SAVED', null);
  });

  it('se salvar falha, o texto fica para a pessoa tentar de novo', async () => {
    AutonomiaGuideAPI.memorias.mockResolvedValue(resposta());
    AutonomiaGuideAPI.corrigirMemoria.mockRejectedValue(new Error('x'));
    const wrapper = montar();
    await flushPromises();

    await wrapper
      .find('[aria-label^="AUTONOMIA_GUIDE.MEMORY.EDIT_NAMED"]')
      .trigger('click');
    await wrapper.find('[data-rascunho]').setValue('Outra coisa');
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(wrapper.find('[data-erro]').text()).toBe(
      'AUTONOMIA_GUIDE.MEMORY.SAVE_FAILED'
    );
    expect(wrapper.find('[data-rascunho]').element.value).toBe('Outra coisa');

    await wrapper.find('[data-rascunho]').setValue('x'.repeat(201));
    expect(wrapper.find('[data-erro]').exists()).toBe(false);
    await wrapper.find('form').trigger('submit');
    await flushPromises();
    expect(wrapper.find('[data-erro]').text()).toBe(
      'AUTONOMIA_GUIDE.MEMORY.TOO_LONG'
    );
  });

  describe('tocar no lápis de outra linha com esta aberta', () => {
    const lapis = (wrapper, secao) =>
      wrapper.find(`[data-secao="${secao}"] [aria-label*="EDIT_NAMED"]`);
    const escrever = async texto => {
      AutonomiaGuideAPI.memorias.mockResolvedValue(resposta());
      const wrapper = montar();
      await flushPromises();
      await lapis(wrapper, 'pessoais').trigger('click');
      await wrapper.find('[data-rascunho]').setValue(texto);
      return wrapper;
    };
    const rascunho = wrapper => wrapper.find('[data-rascunho]').element.value;

    it('salva o que ela escreveu e abre a outra', async () => {
      AutonomiaGuideAPI.corrigirMemoria.mockResolvedValue({
        data: { id: 3, texto: 'Prefere tópicos' },
      });
      const wrapper = await escrever('Prefere tópicos');
      await lapis(wrapper, 'corretora').trigger('click');
      await flushPromises();

      expect(AutonomiaGuideAPI.corrigirMemoria).toHaveBeenCalledWith(
        3,
        'Prefere tópicos'
      );
      expect(wrapper.text()).toContain('Prefere tópicos');
      expect(rascunho(wrapper)).toBe('Funil do Zé = funil Comercial');
      expect(useAlert).not.toHaveBeenCalled();
    });

    it('não salvou: fica nela, com o texto e o erro', async () => {
      AutonomiaGuideAPI.corrigirMemoria.mockRejectedValue(new Error('x'));
      const wrapper = await escrever('Outra coisa');
      // Os dois toques antes de o servidor responder.
      wrapper.find('form').trigger('submit');
      await lapis(wrapper, 'corretora').trigger('click');
      await flushPromises();

      expect(AutonomiaGuideAPI.corrigirMemoria).toHaveBeenCalledTimes(1);
      expect(rascunho(wrapper)).toBe('Outra coisa');
      expect(wrapper.find('[data-erro]').exists()).toBe(true);
    });

    it('continuou escrevendo enquanto salvava: salva o resto antes de trocar', async () => {
      AutonomiaGuideAPI.corrigirMemoria.mockImplementation((id, texto) =>
        Promise.resolve({ data: { id, texto } })
      );
      const wrapper = await escrever('Prefere tópicos');
      lapis(wrapper, 'corretora').trigger('click');
      await wrapper.find('[data-rascunho]').setValue('Prefere tópicos curtos');
      await flushPromises();

      expect(
        AutonomiaGuideAPI.corrigirMemoria.mock.calls.map(([, texto]) => texto)
      ).toEqual(['Prefere tópicos', 'Prefere tópicos curtos']);
      expect(wrapper.text()).toContain('Prefere tópicos curtos');
      expect(rascunho(wrapper)).toBe('Funil do Zé = funil Comercial');
    });

    it('cancelou enquanto salvava e não salvou: a outra abre assim mesmo', async () => {
      let falhar;
      AutonomiaGuideAPI.corrigirMemoria.mockReturnValue(
        new Promise((_, reject) => {
          falhar = reject;
        })
      );
      const wrapper = await escrever('Outra coisa');
      await wrapper.find('form').trigger('submit');
      await botao(wrapper, 'AUTONOMIA_GUIDE.MEMORY.CANCEL').trigger('click');
      await lapis(wrapper, 'corretora').trigger('click');
      falhar(new Error('x'));
      await flushPromises();

      expect(rascunho(wrapper)).toBe('Funil do Zé = funil Comercial');
      expect(wrapper.find('[data-erro]').exists()).toBe(false);
    });

    it('não mudou nada, ou apagou o texto: só troca de linha', async () => {
      const wrapper = await escrever(' ');
      await lapis(wrapper, 'corretora').trigger('click');
      await flushPromises();

      expect(AutonomiaGuideAPI.corrigirMemoria).not.toHaveBeenCalled();
      expect(rascunho(wrapper)).toBe('Funil do Zé = funil Comercial');
    });
  });

  describe('apagar com um toque', () => {
    const cidade = {
      id: 12,
      texto: 'Campinas, SP',
      chave: 'cidade',
      fonte: 'cnpj',
    };
    const site = { id: 13, texto: 'a.com.br', chave: 'site', fonte: 'site' };
    const cnpj = { id: 11, texto: '12.345', chave: 'cnpj', fonte: 'site' };
    const comFatos = resposta({ corretora: [cidade, site, cnpj] });
    const linhas = wrapper =>
      wrapper
        .findAll('[data-secao="corretora"] [data-memoria]')
        .map(linha => linha.attributes('data-memoria'));
    const linha = wrapper => wrapper.find('[data-memoria="12"]');
    const tocar = async wrapper => {
      await linha(wrapper).find('[data-apaga-ou-volta]').trigger('click');
      await flushPromises();
    };
    const passar = () => vi.advanceTimersByTimeAsync(600);

    let wrapper;
    beforeEach(async () => {
      vi.useFakeTimers();
      AutonomiaGuideAPI.memorias.mockReset();
      AutonomiaGuideAPI.apagarMemoria.mockReset();
      AutonomiaGuideAPI.desfazerMemoria.mockReset();
      AutonomiaGuideAPI.memorias.mockResolvedValue(comFatos);
      AutonomiaGuideAPI.apagarMemoria.mockResolvedValue({
        data: { token: 'prova' },
      });
      AutonomiaGuideAPI.desfazerMemoria.mockResolvedValue({
        data: { memoria: cidade },
      });
      wrapper = montar();
      await flushPromises();
    });
    afterEach(() => {
      vi.useRealTimers();
    });

    it('apaga na hora; a linha fica riscada no lugar, com Desfazer e o foco nele', async () => {
      await tocar(wrapper);

      expect(AutonomiaGuideAPI.apagarMemoria).toHaveBeenCalledWith(12);
      expect(linhas(wrapper)).toEqual(['12', '13', '11']);
      expect(linha(wrapper).find('[data-dado]').classes()).toContain(
        'line-through'
      );
      expect(linha(wrapper).find('[data-origem]').text()).toBe(
        'AUTONOMIA_GUIDE.MEMORY.DELETED'
      );
      expect(document.activeElement.getAttribute('aria-label')).toContain(
        'AUTONOMIA_GUIDE.MEMORY.UNDO_NAMED'
      );
      expect(useAlert).not.toHaveBeenCalled();
    });

    it('Desfazer devolve a linha igual', async () => {
      await tocar(wrapper);
      await passar();
      await tocar(wrapper);

      expect(AutonomiaGuideAPI.desfazerMemoria).toHaveBeenCalledWith('prova');
      expect(linhas(wrapper)).toEqual(['12', '13', '11']);
      expect(linha(wrapper).find('[data-origem]').text()).toBe(
        'AUTONOMIA_GUIDE.MEMORY.FROM_CNPJ'
      );
      expect(document.activeElement.getAttribute('aria-label')).toContain(
        'AUTONOMIA_GUIDE.MEMORY.DELETE_NAMED'
      );
    });

    it('tocou no lápis enquanto apagava: não abre a edição do que saiu', async () => {
      linha(wrapper).find('[data-apaga-ou-volta]').trigger('click');
      linha(wrapper).find('[aria-label*="EDIT_NAMED"]').trigger('click');
      await flushPromises();

      expect(wrapper.find('[data-rascunho]').exists()).toBe(false);
      expect(linha(wrapper).find('.line-through').exists()).toBe(true);
    });

    it('já foi escrever em outro campo: o foco fica onde ela está', async () => {
      const campo = document.createElement('textarea');
      document.body.appendChild(campo);
      linha(wrapper).find('[data-apaga-ou-volta]').trigger('click');
      campo.focus();
      await flushPromises();

      expect(linha(wrapper).find('.line-through').exists()).toBe(true);
      expect(document.activeElement).toBe(campo);
      campo.remove();
    });

    it('toque duplo não desfaz nem apaga de novo sem querer', async () => {
      await tocar(wrapper);
      await tocar(wrapper);
      expect(AutonomiaGuideAPI.desfazerMemoria).not.toHaveBeenCalled();

      await passar();
      await tocar(wrapper);
      await tocar(wrapper);
      expect(AutonomiaGuideAPI.apagarMemoria).toHaveBeenCalledTimes(1);
    });

    it('não apagou: a linha volta com o erro, e um toque tenta de novo', async () => {
      AutonomiaGuideAPI.apagarMemoria.mockRejectedValueOnce(new Error('rede'));
      await tocar(wrapper);

      expect(linha(wrapper).find('[data-erro]').text()).toBe(
        'AUTONOMIA_GUIDE.MEMORY.NOT_DELETED'
      );
      expect(linha(wrapper).find('[data-dado]').classes()).not.toContain(
        'line-through'
      );

      await passar();
      await tocar(wrapper);
      expect(linha(wrapper).find('[data-erro]').exists()).toBe(false);
      expect(linha(wrapper).find('.line-through').exists()).toBe(true);
    });

    it('já não existia no servidor: a linha sai', async () => {
      AutonomiaGuideAPI.apagarMemoria.mockRejectedValue({
        response: { status: 404 },
      });
      await tocar(wrapper);

      expect(linhas(wrapper)).toEqual(['13', '11']);
    });

    it('não voltou: continua riscada, com o mesmo botão', async () => {
      AutonomiaGuideAPI.desfazerMemoria.mockRejectedValueOnce(
        new Error('rede')
      );
      await tocar(wrapper);
      await passar();
      await tocar(wrapper);

      expect(linha(wrapper).find('[data-erro]').text()).toBe(
        'AUTONOMIA_GUIDE.MEMORY.NOT_RESTORED'
      );
      expect(linha(wrapper).find('.line-through').exists()).toBe(true);

      await passar();
      await tocar(wrapper);
      expect(AutonomiaGuideAPI.desfazerMemoria).toHaveBeenCalledTimes(2);
      expect(linha(wrapper).find('.line-through').exists()).toBe(false);
    });

    it('a lista se atualiza e a riscada fica no lugar; se o dado já voltou, vale o novo', async () => {
      const atualizar = async corretora => {
        AutonomiaGuideAPI.memorias.mockResolvedValue(resposta({ corretora }));
        emitter.emit(BUS_EVENTS.GUIDE_MEMORIA_UPDATED);
        await passar();
        await flushPromises();
      };
      await tocar(wrapper);
      await atualizar([site, cnpj]);
      expect(linhas(wrapper)).toEqual(['12', '13', '11']);

      await atualizar([{ ...cidade, id: 40, texto: 'Santos, SP' }, site, cnpj]);
      expect(linhas(wrapper)).toEqual(['40', '13', '11']);
    });

    it('trocou de empresa: a riscada da antiga sai com as outras', async () => {
      await tocar(wrapper);
      AutonomiaGuideAPI.corrigirMemoria.mockResolvedValue({
        data: { ...cnpj, texto: '98', sairam: [13] },
      });
      await wrapper
        .find('[data-memoria="11"] [aria-label*="EDIT_NAMED"]')
        .trigger('click');
      await flushPromises();
      await wrapper.find('[data-rascunho]').setValue('98');
      await wrapper.find('form').trigger('submit');
      await flushPromises();

      expect(linhas(wrapper)).toEqual(['11']);
    });

    it('o servidor diz que era de outra empresa: a linha sai', async () => {
      AutonomiaGuideAPI.desfazerMemoria.mockResolvedValue({
        data: { memoria: null },
      });
      await tocar(wrapper);
      await passar();
      await tocar(wrapper);

      expect(linhas(wrapper)).toEqual(['13', '11']);
    });
  });

  describe('os fatos da empresa', () => {
    const fato = (id, chave, texto, extra = {}) => ({
      id,
      chave,
      texto,
      fonte: 'cnpj',
      autor: null,
      ...extra,
    });
    const cnpj = fato(11, 'cnpj', '12.345.678/0001-90');
    const cidade = fato(12, 'cidade', 'Campinas, SP');
    const nome = fato(13, 'nome_fantasia', 'Doce Carla', { fonte: 'site' });

    const corrigir = async (wrapper, id, texto) => {
      await wrapper
        .find(`[data-secao="corretora"] [aria-label*="${id}"]`)
        .trigger('click');
      await wrapper.find('[data-rascunho]').setValue(texto);
      await wrapper.find('form').trigger('submit');
      await flushPromises();
    };

    it('mostra o nome do dado e de onde veio, sem repetir no próprio CNPJ', async () => {
      AutonomiaGuideAPI.memorias.mockResolvedValue(
        resposta({ corretora: [nome, cidade, cnpj] })
      );
      const wrapper = montar();
      await flushPromises();

      const linhas = wrapper.findAll('[data-secao="corretora"] [data-memoria]');
      expect(linhas[0].text()).toContain(
        'AUTONOMIA_GUIDE.MEMORY.FACT.NOME_FANTASIA:'
      );
      expect(linhas[0].find('[data-origem]').text()).toBe(
        'AUTONOMIA_GUIDE.MEMORY.FROM_SITE'
      );
      expect(linhas[1].find('[data-origem]').text()).toBe(
        'AUTONOMIA_GUIDE.MEMORY.FROM_CNPJ'
      );
      expect(linhas[2].find('[data-origem]').exists()).toBe(false);
    });

    it('ao corrigir, o campo tem o nome do dado', async () => {
      AutonomiaGuideAPI.memorias.mockResolvedValue(
        resposta({ corretora: [cidade] })
      );
      const wrapper = montar();
      await flushPromises();
      await wrapper
        .find('[data-secao="corretora"] [aria-label*="EDIT_NAMED"]')
        .trigger('click');

      expect(wrapper.find('[data-rascunho]').attributes('aria-label')).toBe(
        'AUTONOMIA_GUIDE.MEMORY.FACT.CIDADE'
      );
    });

    it('trocar o CNPJ atualiza a lista e diz o que saiu', async () => {
      const novo = { ...cnpj, texto: '98', fonte: 'pessoa', autor: 'Ana' };
      AutonomiaGuideAPI.memorias.mockResolvedValue(
        resposta({ corretora: [cidade, cnpj] })
      );
      AutonomiaGuideAPI.corrigirMemoria.mockResolvedValue({
        data: { ...novo, sairam: [cidade.id] },
      });
      const wrapper = montar();
      await flushPromises();
      await corrigir(wrapper, '12.345', '98');

      expect(wrapper.text()).not.toContain('Campinas');
      expect(useAlert).toHaveBeenCalledWith(
        'AUTONOMIA_GUIDE.MEMORY.SAVED_NEW_CNPJ',
        { duration: 5000 }
      );
    });

    it('o mesmo CNPJ escrito de outro jeito não tira nada', async () => {
      AutonomiaGuideAPI.memorias.mockResolvedValue(
        resposta({ corretora: [cidade, cnpj] })
      );
      AutonomiaGuideAPI.corrigirMemoria.mockResolvedValue({
        data: { ...cnpj, sairam: [] },
      });
      const wrapper = montar();
      await flushPromises();
      await corrigir(wrapper, '12.345', '12345678000190');

      expect(useAlert).toHaveBeenCalledWith(
        'AUTONOMIA_GUIDE.MEMORY.SAVED',
        null
      );
      expect(wrapper.text()).toContain('Campinas');
    });
  });

  // #4082 — o Guia relê a empresa em segundo plano.
  describe('linha nova com a tela aberta', () => {
    const cidade = {
      id: 21,
      texto: 'Campinas',
      chave: 'cidade',
      fonte: 'cnpj',
    };
    const comCidade = resposta({
      corretora: [...resposta().data.corretora, cidade],
    });
    const vezes = quantas =>
      expect(AutonomiaGuideAPI.memorias).toHaveBeenCalledTimes(quantas);

    const sinal = async (evento = BUS_EVENTS.GUIDE_MEMORIA_UPDATED) => {
      emitter.emit(evento);
      await vi.advanceTimersByTimeAsync(500);
      await flushPromises();
    };
    const lapis = (wrapper, texto) =>
      wrapper
        .findAll('[aria-label^="AUTONOMIA_GUIDE.MEMORY.EDIT_NAMED"]')
        .find(item => item.attributes('aria-label').includes(texto));

    let wrapper;
    beforeEach(async () => {
      vi.useFakeTimers();
      AutonomiaGuideAPI.memorias.mockReset();
      AutonomiaGuideAPI.memorias
        .mockResolvedValueOnce(resposta())
        .mockResolvedValue(comCidade);
      wrapper = montar();
      await flushPromises();
    });
    afterEach(() => {
      vi.useRealTimers();
    });

    it('aparece sozinha, sem aviso, com uma busca para vários sinais', async () => {
      emitter.emit(BUS_EVENTS.GUIDE_MEMORIA_UPDATED);
      emitter.emit(BUS_EVENTS.GUIDE_MEMORIA_UPDATED);
      await sinal();

      expect(wrapper.text()).toContain('Campinas');
      expect(wrapper.find('[role="status"]').exists()).toBe(false);
      expect(useAlert).not.toHaveBeenCalled();
      vezes(2);
    });

    it('espera a pessoa terminar a correção', async () => {
      await lapis(wrapper, 'Funil do Zé').trigger('click');
      await wrapper.find('[data-rascunho]').setValue('Funil novo');
      await sinal();

      vezes(1);
      expect(wrapper.find('[data-rascunho]').element.value).toBe('Funil novo');

      await botao(wrapper, 'AUTONOMIA_GUIDE.MEMORY.CANCEL').trigger('click');
      await flushPromises();
      expect(wrapper.text()).toContain('Campinas');
    });

    it('a busca que já tinha saído não traz de volta o que ela apagou', async () => {
      let responder;
      AutonomiaGuideAPI.memorias.mockReset();
      AutonomiaGuideAPI.memorias
        .mockReturnValueOnce(
          new Promise(resolve => {
            responder = resolve;
          })
        )
        .mockResolvedValue(resposta({ pessoais: [] }));
      AutonomiaGuideAPI.apagarMemoria.mockResolvedValue({
        data: { token: 'prova' },
      });
      await sinal();
      await wrapper
        .find('[aria-label^="AUTONOMIA_GUIDE.MEMORY.DELETE_NAMED"]')
        .trigger('click');
      await flushPromises();
      responder(resposta());
      await flushPromises();

      expect(wrapper.find('[data-memoria="3"] .line-through').exists()).toBe(
        true
      );
      vezes(2);
    });

    it('a linha aberta que saiu com o CNPJ antigo não segura a lista nova', async () => {
      let salvar;
      const cnpj = { id: 22, texto: '12.345', chave: 'cnpj', fonte: 'cnpj' };
      const nova = { ...cidade, id: 31, texto: 'Santos' };
      AutonomiaGuideAPI.memorias.mockReset();
      AutonomiaGuideAPI.memorias
        .mockResolvedValueOnce(resposta({ corretora: [cidade, cnpj] }))
        .mockResolvedValue(resposta({ corretora: [nova, cnpj] }));
      AutonomiaGuideAPI.corrigirMemoria.mockReturnValue(
        new Promise(resolve => {
          salvar = resolve;
        })
      );
      await sinal();
      await lapis(wrapper, '12.345').trigger('click');
      await wrapper.find('[data-rascunho]').setValue('98');
      await wrapper.find('form').trigger('submit');
      await lapis(wrapper, 'Campinas').trigger('click');
      salvar({ data: { ...cnpj, texto: '98', sairam: [cidade.id] } });
      await flushPromises();
      await sinal();

      expect(wrapper.text()).toContain('Santos');
    });

    it('falhou a busca: tenta de novo sozinha', async () => {
      AutonomiaGuideAPI.memorias.mockRejectedValueOnce(new Error('rede'));
      await sinal();
      expect(wrapper.text()).not.toContain('Campinas');

      await vi.advanceTimersByTimeAsync(2000);
      await flushPromises();
      expect(wrapper.text()).toContain('Campinas');
    });

    it('falhou sempre: fica a lista que estava, e para de tentar', async () => {
      AutonomiaGuideAPI.memorias.mockReset();
      AutonomiaGuideAPI.memorias.mockRejectedValue(new Error('rede'));
      await sinal();
      await vi.advanceTimersByTimeAsync(60000);
      vezes(4);

      expect(wrapper.find('[role="alert"]').exists()).toBe(false);
      expect(wrapper.findAll('[data-memoria]')).toHaveLength(2);
    });

    it('a conexão voltou: busca o que pode ter chegado sem ela', async () => {
      await sinal(BUS_EVENTS.WEBSOCKET_RECONNECT_COMPLETED);

      expect(wrapper.text()).toContain('Campinas');
    });
  });

  describe('na resposta do Guia', () => {
    const cidade = {
      id: 9,
      chave: 'cidade',
      texto: 'Campinas',
      fonte: 'cnpj',
    };
    const secoes = wrapper =>
      wrapper.findAll('[data-secao]').map(secao => secao.attributes());
    const abrir = async (mostrar, extra) => {
      AutonomiaGuideAPI.memorias.mockResolvedValue(resposta(extra));
      const wrapper = montar({ mostrar });
      await flushPromises();
      return wrapper;
    };

    it('mostra só a parte que ela pediu, com corrigir e apagar', async () => {
      const wrapper = await abrir('empresa', { corretora: [cidade] });

      expect(secoes(wrapper)).toMatchObject([{ 'data-secao': 'corretora' }]);
      expect(wrapper.text()).toContain('Campinas');
      expect(wrapper.text()).not.toContain('AUTONOMIA_GUIDE.MEMORY.KEPT');
      expect(wrapper.find('h3').classes()).toContain('sr-only');
      expect(wrapper.findAll('[data-memoria] button')).toHaveLength(2);
      expect(wrapper.emitted('carregou')).toHaveLength(1);
    });

    it('com as duas partes, os títulos aparecem; a vazia não', async () => {
      const cheias = await abrir('tudo');
      expect(secoes(cheias)).toHaveLength(2);
      expect(cheias.find('h3').classes()).not.toContain('sr-only');

      const soDela = await abrir('tudo', { corretora: [] });
      expect(secoes(soDela)).toMatchObject([{ 'data-secao': 'pessoais' }]);
    });

    it('quem não administra só vê, sem frase de proibição', async () => {
      const wrapper = await abrir('empresa', { pode_editar_corretora: false });

      expect(wrapper.findAll('[data-memoria] button')).toHaveLength(0);
      expect(wrapper.find('[data-so-admin]').exists()).toBe(false);
    });

    it('ficou sem nada: diz isso e ensina o primeiro passo', async () => {
      const wrapper = await abrir('empresa', { corretora: [] });

      expect(wrapper.find('[data-vazio]').text()).toContain(
        'AUTONOMIA_GUIDE.MEMORY.EMPTY_COMPANY_TITLE'
      );
      expect(wrapper.findAll('[data-exemplo]')).toHaveLength(2);
    });
  });

  it('falha passageira ao carregar: tenta de novo sem ela ver', async () => {
    vi.useFakeTimers();
    AutonomiaGuideAPI.memorias
      .mockRejectedValueOnce(new Error('rede'))
      .mockResolvedValueOnce(resposta());
    const wrapper = montar();
    await flushPromises();
    expect(wrapper.find('[role="status"]').exists()).toBe(true);

    await vi.advanceTimersByTimeAsync(2000);
    await flushPromises();
    expect(wrapper.findAll('[data-memoria]')).toHaveLength(2);
    vi.useRealTimers();
  });

  it('erro ao carregar diz o que fazer e deixa tentar de novo', async () => {
    vi.useFakeTimers();
    AutonomiaGuideAPI.memorias
      .mockRejectedValueOnce(new Error('rede'))
      .mockRejectedValueOnce(new Error('rede'))
      .mockRejectedValueOnce(new Error('rede'))
      .mockResolvedValueOnce(resposta());
    const wrapper = montar();
    await vi.advanceTimersByTimeAsync(7000);
    await flushPromises();

    expect(wrapper.find('[role="alert"]').text()).toContain(
      'AUTONOMIA_GUIDE.MEMORY.LOAD_FAILED'
    );
    await botao(wrapper, 'AUTONOMIA_GUIDE.MEMORY.RETRY').trigger('click');
    await flushPromises();

    expect(wrapper.findAll('[data-memoria]')).toHaveLength(2);
    vi.useRealTimers();
  });
});
