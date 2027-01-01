<script setup>
import { ref, computed, nextTick, onMounted, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import AutonomiaGuideAPI from 'dashboard/api/autonomiaGuide';
import Button from 'dashboard/components-next/button/Button.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import { novaListaAnotada } from './listaAnotada';
import { useAnotacoesEmDia } from './useAnotacoesEmDia';

// #933 — "O que eu sei": o que o Guia lembra da pessoa e da corretora. Dá para
// corrigir no lugar e apagar com um toque: a linha fica riscada, com "Desfazer",
// até a pessoa mudar de conversa. Vazio, ensina a primeira frase e deixa tocar num
// exemplo, que vai para o Guia.
//
// Também entra na resposta de "o que você sabe da minha empresa?" (`mostrar`): só o que ela quis ver.
const props = defineProps({
  // '' é a tela inteira, no lugar da conversa.
  mostrar: {
    type: String,
    default: '',
    validator: valor => ['', 'empresa', 'pessoa', 'tudo'].includes(valor),
  },
  // A que as respostas da conversa dividem (`novaListaAnotada`).
  lista: { type: Object, default: null },
});
const emit = defineEmits(['perguntar', 'carregou']);

const { t } = useI18n();

const TAMANHO = 200;

const {
  memorias,
  podeEditarCorretora,
  carregou,
  carregando,
  carregamento,
  falhou,
  editando,
  rascunho,
  salvando,
  erro,
  salvamento,
} = props.lista || novaListaAnotada();
// A linha aberta que veio de outra resposta não puxa o foco: ela pode estar escrevendo a próxima mensagem.
const abertaAqui = ref(null);
const botoes = ref([]);
const mensagemDeErro = ref([]);
const raiz = ref(null);

const todas = computed(() => [
  {
    id: 'pessoais',
    titulo: t('AUTONOMIA_GUIDE.MEMORY.ABOUT_YOU'),
    vazio: t('AUTONOMIA_GUIDE.MEMORY.EMPTY_YOU_TITLE'),
    editavel: true,
    exemplos: [
      t('AUTONOMIA_GUIDE.MEMORY.EXAMPLE_YOU_1'),
      t('AUTONOMIA_GUIDE.MEMORY.EXAMPLE_YOU_2'),
    ],
  },
  {
    id: 'corretora',
    titulo: t('AUTONOMIA_GUIDE.MEMORY.ABOUT_COMPANY'),
    vazio: t('AUTONOMIA_GUIDE.MEMORY.EMPTY_COMPANY_TITLE'),
    editavel: podeEditarCorretora.value,
    exemplos: podeEditarCorretora.value
      ? [
          t('AUTONOMIA_GUIDE.MEMORY.EXAMPLE_COMPANY_1'),
          t('AUTONOMIA_GUIDE.MEMORY.EXAMPLE_COMPANY_2'),
        ]
      : [],
  },
]);

const PEDIDAS = { empresa: ['corretora'], pessoa: ['pessoais'] };
const secoes = computed(() => {
  if (!props.mostrar) return todas.value;
  const pedidas = todas.value.filter(
    ({ id }) => !PEDIDAS[props.mostrar] || PEDIDAS[props.mostrar].includes(id)
  );
  // Na resposta, a parte vazia só ensina o primeiro passo quando não há mais nada para ver.
  const comAlgo = pedidas.filter(({ id }) => memorias.value[id].length);
  return comAlgo.length ? comAlgo : pedidas;
});
// Com uma parte só, a pergunta e a fala já dizem qual é.
const semTitulo = computed(() => props.mostrar && secoes.value.length === 1);

// A linha apagada fica no lugar, com o "Desfazer", quando a lista se atualiza. Sai se o mesmo dado já voltou.
const comAsApagadas = (secao, novas = []) => {
  const lista = [...novas];
  memorias.value[secao].forEach((item, posicao) => {
    const voltou = novas.some(
      nova => nova.id === item.id || (item.chave && nova.chave === item.chave)
    );
    if (item.token && !voltou) lista.splice(posicao, 0, item);
  });
  return lista;
};

const aplicar = data => {
  falhou.value = false;
  carregou.value = true;
  memorias.value = {
    pessoais: comAsApagadas('pessoais', data?.pessoais),
    corretora: comAsApagadas('corretora', data?.corretora),
  };
  podeEditarCorretora.value = data?.pode_editar_corretora === true;
};

// A resposta acabou de chegar: uma falha passageira se resolve sem ela ver.
const ESPERAS_MS = [2000, 5000];
const buscar = async (falhas = 0) => {
  try {
    return await AutonomiaGuideAPI.memorias();
  } catch (falha) {
    if (falhas >= ESPERAS_MS.length) throw falha;
    await new Promise(pronto => {
      setTimeout(pronto, ESPERAS_MS[falhas]);
    });
    return buscar(falhas + 1);
  }
};

const trazer = async () => {
  carregando.value = true;
  falhou.value = false;
  try {
    const { data } = await buscar();
    aplicar(data);
  } catch {
    falhou.value = true;
  } finally {
    carregando.value = false;
    carregamento.value = null;
  }
};
const carregar = async () => {
  carregamento.value ||= trazer();
  await carregamento.value;
  emit('carregou');
};

// O fato da empresa tem nome ("Cidade"); a anotação livre é só a frase.
const nomeDoFato = item =>
  item.chave
    ? t(`AUTONOMIA_GUIDE.MEMORY.FACT.${item.chave.toUpperCase()}`)
    : '';

const porExtenso = item =>
  item.chave ? `${nomeDoFato(item)}, ${item.texto}` : item.texto;

// De onde veio. No próprio site e no próprio CNPJ, a linha já diz.
const origem = item => {
  if (item.autor) {
    return t('AUTONOMIA_GUIDE.MEMORY.TAUGHT_BY', { nome: item.autor });
  }
  if (!item.chave || item.chave === item.fonte) return '';
  if (item.fonte === 'site') return t('AUTONOMIA_GUIDE.MEMORY.FROM_SITE');
  if (item.fonte === 'cnpj') return t('AUTONOMIA_GUIDE.MEMORY.FROM_CNPJ');
  return '';
};

const trocar = (secao, id, novo) => {
  memorias.value = {
    ...memorias.value,
    [secao]: memorias.value[secao]
      .map(item => (item.id === id ? novo : item))
      .filter(Boolean),
  };
};

const cancelar = () => {
  editando.value = null;
  rascunho.value = '';
};

// Trocou o CNPJ ou o site: o servidor tira o que veio do antigo e diz quais linhas saíram.
const tirarAsAntigas = (item, sairam = []) => {
  if (!sairam.length) return t('AUTONOMIA_GUIDE.MEMORY.SAVED');
  const antigas = [item.chave];
  // O site que veio do CNPJ antigo leva junto o que foi lido dele.
  if (
    memorias.value.corretora.some(
      ({ chave, fonte }) => chave === 'site' && fonte === 'cnpj'
    )
  )
    antigas.push('site');
  // A riscada que era do antigo também sai: não há o que trazer de volta.
  const riscadas = memorias.value.corretora
    .filter(linha => linha.token && antigas.includes(linha.fonte))
    .map(linha => linha.id);
  [...sairam, ...riscadas].forEach(id => trocar('corretora', id, null));
  if (sairam.includes(editando.value)) cancelar();
  return item.chave === 'cnpj'
    ? t('AUTONOMIA_GUIDE.MEMORY.SAVED_NEW_CNPJ')
    : t('AUTONOMIA_GUIDE.MEMORY.SAVED_NEW_SITE');
};

// `calada`: ela tocou em outro lápis, e o aviso cobriria os botões. A linha já mostra o texto novo. -> salvou?
const gravar = async (secao, item, texto, calada) => {
  salvando.value = true;
  erro.value = '';
  try {
    const { data } = await AutonomiaGuideAPI.corrigirMemoria(item.id, texto);
    trocar(secao, item.id, { ...item, ...data, erro: '' });
    // Continuou escrevendo enquanto salvava: o que veio depois fica no campo.
    if (editando.value === item.id && rascunho.value.trim() === texto)
      cancelar();
    const aviso = tirarAsAntigas(item, data.sairam);
    const saiuAlgo = data.sairam?.length > 0;
    if (saiuAlgo || !calada)
      useAlert(aviso, saiuAlgo ? { duration: 5000 } : null);
    return true;
  } catch {
    // Embaixo do campo, e não num aviso que some: no celular ele cobria o botão Salvar.
    erro.value =
      texto.length > TAMANHO
        ? t('AUTONOMIA_GUIDE.MEMORY.TOO_LONG')
        : t('AUTONOMIA_GUIDE.MEMORY.SAVE_FAILED');
    return false;
  } finally {
    salvando.value = false;
  }
};

const salvar = (secao, item, calada = false) => {
  const texto = rascunho.value.trim();
  if (!salvamento.value && texto) {
    salvamento.value = gravar(secao, item, texto, calada).finally(() => {
      salvamento.value = null;
    });
  }
  return salvamento.value;
};

const linhaDe = (secao, id) =>
  memorias.value[secao].find(item => item.id === id);

// O que ela escreveu na linha aberta. Tocar no lápis de outra não joga fora: salva antes. -> pode sair dela?
const guardarAAberta = async () => {
  // Não salvou: fica nela, a não ser que ela já tenha tocado em Cancelar.
  if (salvamento.value && !(await salvamento.value))
    return editando.value === null;
  const secao = Object.keys(memorias.value).find(nome =>
    linhaDe(nome, editando.value)
  );
  const aberta = secao && linhaDe(secao, editando.value);
  const texto = rascunho.value.trim();
  if (!aberta || !texto || texto === aberta.texto) return true;
  salvar(secao, aberta, true);
  // De novo, até não sobrar nada do que ela escreveu enquanto salvava.
  return guardarAAberta();
};

const editar = async (secao, { id }) => {
  if (!(await guardarAAberta())) return;
  // A troca do CNPJ pode ter levado esta linha, ou ela acabou de tocar na lixeira.
  const item = linhaDe(secao, id);
  if (!item || item.mexendo || item.token) return;
  abertaAqui.value = id;
  editando.value = id;
  rascunho.value = item.texto;
  erro.value = '';
};

// Só com o mouse em cima. No toque, ou com o foco que volta para a lixeira, a dica cobriria a linha de cima.
const semMouse = window.matchMedia?.('(hover: none)')?.matches;
const dica = content => ({ content, triggers: ['hover'], disabled: semMouse });

// O "Desfazer" nasce em cima da lixeira: o segundo toque de quem toca duas vezes não vale.
const TOQUE_DUPLO_MS = 500;
let mudou = { id: null, quando: 0 };
const semQuerer = ({ id, mexendo }) =>
  mexendo || (mudou.id === id && Date.now() - mudou.quando < TOQUE_DUPLO_MS);

// O botão em que ela tocou deu lugar a outro: o foco vai junto, se ela ainda não foi para outro lugar.
const terminou = async id => {
  mudou = { id, quando: Date.now() };
  await nextTick();
  if (document.activeElement && document.activeElement !== document.body)
    return;
  raiz.value
    ?.querySelector(`[data-memoria="${id}"] [data-apaga-ou-volta]`)
    ?.focus({ preventScroll: true });
};

const apagar = async (secao, item) => {
  if (semQuerer(item)) return;
  trocar(secao, item.id, { ...item, mexendo: true, erro: '' });
  try {
    const { data } = await AutonomiaGuideAPI.apagarMemoria(item.id);
    trocar(secao, item.id, { ...item, token: data.token, erro: '' });
  } catch (falha) {
    // 404: já não existe, porque outra pessoa apagou ou porque só a resposta se perdeu.
    const naoExiste = falha.response?.status === 404;
    const comErro = {
      ...item,
      erro: t('AUTONOMIA_GUIDE.MEMORY.NOT_DELETED'),
    };
    trocar(secao, item.id, naoExiste ? null : comErro);
  }
  terminou(item.id);
};

const desfazer = async (secao, item) => {
  if (semQuerer(item)) return;
  trocar(secao, item.id, { ...item, mexendo: true, erro: '' });
  let { id } = item;
  try {
    const { data } = await AutonomiaGuideAPI.desfazerMemoria(item.token);
    id = data.memoria?.id ?? id;
    // Volta a que vale agora, que pode ser uma mais nova. Nenhuma: era de uma empresa que não é mais a dela.
    trocar(secao, item.id, data.memoria);
  } catch {
    trocar(secao, item.id, {
      ...item,
      erro: t('AUTONOMIA_GUIDE.MEMORY.NOT_RESTORED'),
    });
  }
  terminou(id);
};

const { atualizar } = useAnotacoesEmDia({
  ocupada: computed(
    () =>
      carregando.value ||
      salvando.value ||
      editando.value !== null ||
      Object.values(memorias.value)
        .flat()
        .some(item => item.mexendo)
  ),
  buscar: () => AutonomiaGuideAPI.memorias(),
  aplicar,
});

// Mexeu no texto: o erro de antes não vale mais.
watch(rascunho, () => {
  erro.value = '';
});
// Não salvou com o fim do formulário fora da tela, pelo teclado ou pelo lápis de outra resposta: o campo, o erro
// e o Salvar aparecem. Já à vista, nada se mexe.
watch(erro, async novo => {
  if (!novo) return;
  await nextTick();
  [botoes, mensagemDeErro].forEach(({ value }) =>
    value[0]?.scrollIntoView?.({ block: 'nearest' })
  );
});

onMounted(() => {
  if (!carregou.value) return carregar();
  emit('carregou');
  return atualizar();
});
</script>

<template>
  <div ref="raiz" class="flex flex-col gap-6 w-full">
    <p
      v-if="carregando"
      class="flex items-center gap-2 mb-0 text-n-slate-11"
      :class="{ 'px-3 py-2': mostrar }"
      role="status"
    >
      <span
        class="i-lucide-loader-circle animate-spin size-4 shrink-0"
        aria-hidden="true"
      />
      {{ $t('AUTONOMIA_GUIDE.MEMORY.LOADING') }}
    </p>
    <div
      v-else-if="falhou"
      class="flex flex-col items-start gap-2"
      :class="{ 'px-3 py-2': mostrar }"
      role="alert"
    >
      <p class="mb-0 text-n-ruby-11">
        {{ $t('AUTONOMIA_GUIDE.MEMORY.LOAD_FAILED') }}
      </p>
      <Button
        :label="$t('AUTONOMIA_GUIDE.MEMORY.RETRY')"
        icon="i-lucide-refresh-cw"
        slate
        faded
        class="min-h-11"
        @click="carregar"
      />
    </div>
    <template v-else-if="!carregando && !falhou">
      <p v-if="!mostrar" class="mb-0 text-xs text-n-slate-11">
        {{ $t('AUTONOMIA_GUIDE.MEMORY.KEPT') }}
      </p>
      <section
        v-for="(secao, indice) in secoes"
        :key="secao.id"
        class="flex flex-col gap-2"
        :data-secao="secao.id"
      >
        <h3
          class="mb-0 text-sm font-medium text-n-slate-12"
          :class="{
            'px-3': mostrar,
            'pt-2': mostrar && indice === 0,
            'sr-only': semTitulo,
          }"
        >
          {{ secao.titulo }}
        </h3>
        <p
          v-if="!secao.editavel && !semTitulo"
          class="mb-0 text-xs text-n-slate-11"
          :class="{ 'px-3': mostrar }"
          data-so-admin
        >
          {{ $t('AUTONOMIA_GUIDE.MEMORY.ONLY_ADMIN') }}
        </p>
        <div
          v-if="!memorias[secao.id].length"
          class="flex flex-col gap-2"
          :class="{ 'px-3 py-2': mostrar }"
          data-vazio
        >
          <p class="mb-0 font-medium text-n-slate-12">{{ secao.vazio }}</p>
          <p class="mb-0 text-n-slate-11">
            {{ $t('AUTONOMIA_GUIDE.MEMORY.EMPTY_TEXT') }}
          </p>
          <button
            v-for="exemplo in secao.exemplos"
            :key="exemplo"
            type="button"
            data-exemplo
            class="text-left text-sm text-n-slate-12 bg-n-alpha-1 hover:bg-n-alpha-2 rounded-lg px-3 py-2 min-h-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
            @click="emit('perguntar', exemplo)"
          >
            {{ exemplo }}
          </button>
        </div>
        <ul v-else class="flex flex-col gap-1 m-0 p-0 list-none">
          <li
            v-for="item in memorias[secao.id]"
            :key="item.id"
            :data-memoria="item.id"
            class="flex items-stretch gap-3 min-h-[52px] rounded-lg [@media(hover:hover)]:hover:bg-n-alpha-1"
            :class="{ 'bg-n-alpha-1': editando === item.id }"
          >
            <form
              v-if="editando === item.id"
              class="flex flex-col flex-1 gap-6 p-3"
              @submit.prevent="salvar(secao.id, item)"
            >
              <div class="flex flex-col gap-1">
                <TextArea
                  :id="`guia-memoria-${item.id}`"
                  v-model="rascunho"
                  :label="
                    nomeDoFato(item) || $t('AUTONOMIA_GUIDE.MEMORY.EDIT_LABEL')
                  "
                  custom-text-area-class="!text-base"
                  min-height="1.5rem"
                  class="!gap-1.5"
                  :message-type="erro ? 'error' : 'info'"
                  auto-height
                  :autofocus="abertaAqui === item.id"
                  @keydown.enter.prevent="salvar(secao.id, item)"
                  @keydown.esc.prevent="cancelar"
                />
                <p
                  v-if="erro"
                  ref="mensagemDeErro"
                  class="mb-0 text-xs text-n-ruby-11 scroll-mt-28"
                  role="alert"
                  data-erro
                >
                  {{ erro }}
                </p>
              </div>
              <div ref="botoes" class="flex flex-wrap gap-3 scroll-mb-4">
                <Button
                  type="submit"
                  :label="$t('AUTONOMIA_GUIDE.MEMORY.SAVE')"
                  :is-loading="salvando"
                  :disabled="!rascunho.trim()"
                  blue
                  class="min-h-11"
                />
                <Button
                  type="button"
                  :label="$t('AUTONOMIA_GUIDE.MEMORY.CANCEL')"
                  slate
                  faded
                  class="min-h-11"
                  @click="cancelar"
                />
              </div>
            </form>
            <template v-else>
              <p
                class="flex flex-col flex-1 justify-center min-w-0 min-h-11 px-3 py-2 mb-0 text-sm text-n-slate-12 break-words"
              >
                <span
                  :class="{ 'line-through text-n-slate-11': item.token }"
                  data-dado
                >
                  <span v-if="item.chave" class="text-n-slate-11">
                    {{ `${nomeDoFato(item)}: ` }}
                  </span>
                  {{ item.texto }}
                </span>
                <span
                  v-if="item.erro"
                  class="text-xs text-n-ruby-11"
                  role="alert"
                  data-erro
                >
                  {{ item.erro }}
                </span>
                <span
                  v-else-if="item.token || origem(item)"
                  class="text-xs text-n-slate-11"
                  data-origem
                >
                  {{
                    item.token
                      ? $t('AUTONOMIA_GUIDE.MEMORY.DELETED')
                      : origem(item)
                  }}
                </span>
              </p>
              <div
                v-if="secao.editavel"
                class="flex shrink-0 self-center justify-end gap-3 w-[108px] [@media(hover:hover)]:mr-1"
              >
                <Button
                  v-if="item.token"
                  :label="$t('AUTONOMIA_GUIDE.MEMORY.UNDO')"
                  :aria-label="
                    $t('AUTONOMIA_GUIDE.MEMORY.UNDO_NAMED', {
                      texto: porExtenso(item),
                    })
                  "
                  :is-loading="item.mexendo"
                  slate
                  faded
                  class="min-h-11 !px-3"
                  :class="{ 'me-3 [@media(hover:hover)]:me-2': mostrar }"
                  data-apaga-ou-volta
                  @click="desfazer(secao.id, item)"
                />
                <template v-else>
                  <Button
                    v-tooltip="dica($t('AUTONOMIA_GUIDE.MEMORY.EDIT'))"
                    :aria-label="
                      $t('AUTONOMIA_GUIDE.MEMORY.EDIT_NAMED', {
                        texto: porExtenso(item),
                      })
                    "
                    icon="i-lucide-pencil"
                    ghost
                    slate
                    lg
                    class="!text-n-slate-11"
                    @click="editar(secao.id, item)"
                  />
                  <Button
                    v-tooltip="dica($t('AUTONOMIA_GUIDE.MEMORY.DELETE'))"
                    :aria-label="
                      $t('AUTONOMIA_GUIDE.MEMORY.DELETE_NAMED', {
                        texto: porExtenso(item),
                      })
                    "
                    icon="i-lucide-trash-2"
                    :is-loading="item.mexendo"
                    ghost
                    slate
                    lg
                    class="!text-n-slate-11"
                    data-apaga-ou-volta
                    @click="apagar(secao.id, item)"
                  />
                </template>
              </div>
            </template>
          </li>
        </ul>
      </section>
    </template>
  </div>
</template>
