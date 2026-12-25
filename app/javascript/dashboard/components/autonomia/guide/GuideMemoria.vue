<script setup>
import { ref, computed, nextTick, onMounted, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import AutonomiaGuideAPI from 'dashboard/api/autonomiaGuide';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import { useAnotacoesEmDia } from './useAnotacoesEmDia';

// #933 — "O que eu sei": o que o Guia lembra da pessoa e da corretora. Dá para
// corrigir no lugar e apagar (com confirmação, porque não tem desfazer). Vazio,
// ensina a primeira frase e deixa tocar num exemplo, que vai para o Guia.
const emit = defineEmits(['perguntar']);

const { t } = useI18n();

const TAMANHO = 200;

const memorias = ref({ pessoais: [], corretora: [] });
const podeEditarCorretora = ref(false);
const carregando = ref(true);
const falhou = ref(false);
const editando = ref(null);
const rascunho = ref('');
const salvando = ref(false);
const erro = ref('');
const botoes = ref([]);
const paraApagar = ref(null);
const apagando = ref(false);
const dialogo = ref(null);

const secoes = computed(() => [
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

const aplicar = data => {
  falhou.value = false;
  memorias.value = {
    pessoais: data?.pessoais || [],
    corretora: data?.corretora || [],
  };
  podeEditarCorretora.value = data?.pode_editar_corretora === true;
};

const carregar = async () => {
  carregando.value = true;
  falhou.value = false;
  try {
    const { data } = await AutonomiaGuideAPI.memorias();
    aplicar(data);
  } catch {
    falhou.value = true;
  } finally {
    carregando.value = false;
  }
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

const editar = item => {
  editando.value = item.id;
  rascunho.value = item.texto;
  erro.value = '';
};

const cancelar = () => {
  editando.value = null;
  rascunho.value = '';
};

// Trocou o CNPJ ou o site: o servidor tira o que veio do antigo e diz quais linhas saíram.
const tirarAsAntigas = (item, sairam = []) => {
  if (!sairam.length) return t('AUTONOMIA_GUIDE.MEMORY.SAVED');
  sairam.forEach(id => trocar('corretora', id, null));
  if (sairam.includes(editando.value)) cancelar();
  return item.chave === 'cnpj'
    ? t('AUTONOMIA_GUIDE.MEMORY.SAVED_NEW_CNPJ')
    : t('AUTONOMIA_GUIDE.MEMORY.SAVED_NEW_SITE');
};

const salvar = async (secao, item) => {
  const texto = rascunho.value.trim();
  if (!texto || salvando.value) return;
  salvando.value = true;
  erro.value = '';
  try {
    const { data } = await AutonomiaGuideAPI.corrigirMemoria(item.id, texto);
    trocar(secao, item.id, { ...item, ...data });
    if (editando.value === item.id) cancelar();
    useAlert(
      tirarAsAntigas(item, data.sairam),
      data.sairam?.length ? { duration: 5000 } : null
    );
  } catch {
    // Já está corrigindo outra linha: o erro não é dela.
    if (editando.value !== item.id) {
      useAlert(t('AUTONOMIA_GUIDE.MEMORY.SAVE_FAILED'));
      return;
    }
    // Embaixo do campo, e não num aviso que some: no celular ele cobria o botão Salvar.
    erro.value =
      texto.length > TAMANHO
        ? t('AUTONOMIA_GUIDE.MEMORY.TOO_LONG')
        : t('AUTONOMIA_GUIDE.MEMORY.SAVE_FAILED');
    // Salvou pelo teclado com o fim do formulário fora da tela: o erro e o Salvar aparecem. Já à vista, nada se mexe.
    await nextTick();
    botoes.value[0]?.scrollIntoView?.({ block: 'nearest' });
  } finally {
    salvando.value = false;
  }
};

// A lista fica borrada atrás da pergunta: é aqui que a pessoa vê se tocou na linha certa.
const oQueVaiSair = computed(() => {
  const item = paraApagar.value?.item;
  if (!item) return '';
  return item.chave ? `${nomeDoFato(item)}: ${item.texto}` : item.texto;
});

const pedirParaApagar = (secao, item) => {
  paraApagar.value = { secao, item };
  dialogo.value?.open();
};

const apagar = async () => {
  const alvo = paraApagar.value;
  if (!alvo || apagando.value) return;
  apagando.value = true;
  try {
    await AutonomiaGuideAPI.apagarMemoria(alvo.item.id);
    trocar(alvo.secao, alvo.item.id, null);
    dialogo.value?.close();
    useAlert(t('AUTONOMIA_GUIDE.MEMORY.FORGOTTEN'));
  } catch {
    useAlert(t('AUTONOMIA_GUIDE.MEMORY.DELETE_FAILED'));
  } finally {
    apagando.value = false;
  }
};

useAnotacoesEmDia({
  ocupada: computed(
    () =>
      carregando.value ||
      salvando.value ||
      apagando.value ||
      editando.value !== null ||
      paraApagar.value !== null
  ),
  buscar: () => AutonomiaGuideAPI.memorias(),
  aplicar,
});

// Mexeu no texto: o erro de antes não vale mais.
watch(rascunho, () => {
  erro.value = '';
});

onMounted(carregar);
</script>

<template>
  <div class="flex flex-col gap-6 w-full">
    <p
      v-if="carregando"
      class="flex items-center gap-2 mb-0 text-n-slate-11"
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
      <p class="mb-0 text-xs text-n-slate-11">
        {{ $t('AUTONOMIA_GUIDE.MEMORY.KEPT') }}
      </p>
      <section
        v-for="secao in secoes"
        :key="secao.id"
        class="flex flex-col gap-2"
        :data-secao="secao.id"
      >
        <h3 class="mb-0 text-xs font-medium text-n-slate-11">
          {{ secao.titulo }}
        </h3>
        <p
          v-if="!secao.editavel"
          class="mb-0 text-xs text-n-slate-11"
          data-so-admin
        >
          {{ $t('AUTONOMIA_GUIDE.MEMORY.ONLY_ADMIN') }}
        </p>
        <div
          v-if="!memorias[secao.id].length"
          class="flex flex-col gap-2"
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
            data-memoria
            class="flex items-stretch gap-3 rounded-lg [@media(hover:hover)]:hover:bg-n-alpha-1"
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
                  autofocus
                  @keydown.enter.prevent="salvar(secao.id, item)"
                  @keydown.esc.prevent="cancelar"
                />
                <p
                  v-if="erro"
                  class="mb-0 text-xs text-n-ruby-11"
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
                <span>
                  <span v-if="item.chave" class="text-n-slate-11">
                    {{ `${nomeDoFato(item)}: ` }}
                  </span>
                  {{ item.texto }}
                </span>
                <span
                  v-if="origem(item)"
                  class="text-xs text-n-slate-11"
                  data-origem
                >
                  {{ origem(item) }}
                </span>
              </p>
              <template v-if="secao.editavel">
                <Button
                  v-tooltip="$t('AUTONOMIA_GUIDE.MEMORY.EDIT')"
                  :aria-label="
                    $t('AUTONOMIA_GUIDE.MEMORY.EDIT_NAMED', {
                      texto: porExtenso(item),
                    })
                  "
                  icon="i-lucide-pencil"
                  ghost
                  slate
                  lg
                  class="shrink-0 self-center"
                  @click="editar(item)"
                />
                <Button
                  v-tooltip="$t('AUTONOMIA_GUIDE.MEMORY.DELETE')"
                  :aria-label="
                    $t('AUTONOMIA_GUIDE.MEMORY.DELETE_NAMED', {
                      texto: porExtenso(item),
                    })
                  "
                  icon="i-lucide-trash-2"
                  ghost
                  slate
                  lg
                  class="shrink-0 self-center"
                  @click="pedirParaApagar(secao.id, item)"
                />
              </template>
            </template>
          </li>
        </ul>
      </section>
    </template>

    <Dialog
      ref="dialogo"
      type="alert"
      width="sm"
      mobile-margin
      :title="$t('AUTONOMIA_GUIDE.MEMORY.CONFIRM_TITLE')"
      :description="
        $t('AUTONOMIA_GUIDE.MEMORY.CONFIRM_TEXT', { texto: oQueVaiSair })
      "
      :confirm-button-label="$t('AUTONOMIA_GUIDE.MEMORY.CONFIRM')"
      :cancel-button-label="$t('AUTONOMIA_GUIDE.MEMORY.KEEP')"
      :is-loading="apagando"
      @confirm="apagar"
      @close="paraApagar = null"
    />
  </div>
</template>
