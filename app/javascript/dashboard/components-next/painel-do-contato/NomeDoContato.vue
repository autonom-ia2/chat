<script setup>
// #4260 — o nome do contato no painel: tocar no nome ou no lápis edita ali mesmo. O servidor acerta sozinho o nome quando é
// seguro; na dúvida, mostra o do WhatsApp com "Usar este nome". Toda troca tem "Desfazer". Sem poder editar, só o nome.
// Falha ao conferir o WhatsApp não aparece: a tela fica com o nome que já tinha.
import { computed, nextTick, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'dashboard/composables/store';
import { useAoFicar } from 'dashboard/composables/useAoFicar';
import ContactAPI from 'dashboard/api/contacts';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import { conferirNome, esquecerConferencia } from './conferirNome';

const props = defineProps({
  contact: { type: Object, required: true },
  conversationId: { type: [Number, String], default: null },
  podeEditar: { type: Boolean, default: false },
});
const editando = defineModel('editando', { type: Boolean, default: false });

const { t } = useI18n();
const store = useStore();
const aoFicar = useAoFicar();
const P = 'PAINEL_DO_CONTATO.NOME';
const TAMANHO_MAXIMO = 255;
const idDoCampo = useId();
const idDoErro = useId();

const nome = computed(() => props.contact.name || props.contact.phone_number);

const sugestao = ref('');
// { nome: o que volta, novo: o que a pessoa pôs, automatica: a troca foi do servidor }
const troca = ref(null);
const rascunho = ref('');
// 'usar', 'salvar' ou 'desfazer', enquanto o servidor responde.
const ocupado = ref('');
const erro = ref('');
const campo = ref(null);
const lapis = ref(null);
const desfazerRef = ref(null);

// Muda a cada contato: a resposta que chega depois da troca de conversa é descartada.
let vez = 0;
// O nome que esta tela já conhece: outro, vindo de fora, confere de novo.
let conhecido = '';
// A resposta ou o nome novo chegou com a edição aberta: quem cancela ainda precisa ver a troca e o "Desfazer".
let ficouPraDepois = false;

const guardar = contato => {
  conhecido = contato.name;
  store.dispatch('contacts/guardarNome', contato);
};

// O cartão que chega depois de a pessoa já estar na tela empurra o que estava ali: o toque que ia para outro botão não conta.
const DEMOROU = 100;
const SEM_TOQUE = 500;
let aceitaToqueEm = 0;

const conferir = async () => {
  if (!props.podeEditar) return;
  vez += 1;
  const desta = vez;
  const inicio = Date.now();
  try {
    const { data } = await conferirNome(props.contact, props.conversationId);
    if (desta !== vez || editando.value || ocupado.value) {
      ficouPraDepois = editando.value;
      return;
    }
    if (Date.now() - inicio > DEMOROU) aceitaToqueEm = Date.now() + SEM_TOQUE;
    guardar(data.payload);
    sugestao.value = data.sugestao || '';
    if (data.anterior) {
      troca.value = { nome: data.anterior, automatica: true };
    } else if (troca.value?.novo !== data.payload.name) {
      troca.value = null;
    }
  } catch {
    // Sem a resposta, o nome fica como está.
  }
};

const zerar = () => {
  vez += 1;
  conhecido = props.contact.name;
  ficouPraDepois = false;
  editando.value = false;
  sugestao.value = '';
  troca.value = null;
  ocupado.value = '';
  erro.value = '';
};

watch(
  [() => props.contact.id, () => props.conversationId, () => props.podeEditar],
  () => {
    zerar();
    aoFicar(conferir);
  },
  { immediate: true }
);
watch(
  () => props.contact.name,
  agora => {
    if (agora === conhecido || ocupado.value) return;
    if (editando.value) {
      ficouPraDepois = true;
      return;
    }
    conhecido = agora;
    conferir();
  }
);

const focar = async alvo => {
  await nextTick();
  (alvo.value?.$el || alvo.value)?.focus();
};

const editar = async () => {
  rascunho.value = props.contact.name || '';
  erro.value = '';
  editando.value = true;
  await nextTick();
  campo.value?.focus();
  campo.value?.select();
};

const cancelar = () => {
  if (ocupado.value) return;
  editando.value = false;
  erro.value = '';
  focar(lapis);
  if (!ficouPraDepois) return;
  ficouPraDepois = false;
  conferir();
};

// Pede ao servidor e só mexe na tela se ela ainda é a do mesmo contato.
const pedir = async (acao, pedido) => {
  if (ocupado.value) return false;
  vez += 1;
  const desta = vez;
  ocupado.value = acao;
  erro.value = '';
  esquecerConferencia();
  try {
    const resposta = await pedido();
    if (desta !== vez) return false;
    if (resposta?.data?.payload) guardar(resposta.data.payload);
    return true;
  } catch {
    if (desta === vez) erro.value = acao;
    return false;
  } finally {
    if (desta === vez) ocupado.value = '';
  }
};

const gravar = novo => {
  conhecido = novo;
  return store.dispatch('contacts/update', {
    id: props.contact.id,
    name: novo,
  });
};

const salvar = async () => {
  const novo = rascunho.value.trim();
  const antes = props.contact.name;
  if (!novo) return;
  if (novo === antes) {
    cancelar();
    return;
  }
  if (!(await pedir('salvar', () => gravar(novo)))) return;
  troca.value = antes ? { nome: antes, novo: conhecido } : null;
  editando.value = false;
  ficouPraDepois = false;
  focar(lapis);
};

const usar = async () => {
  if (Date.now() < aceitaToqueEm) return;
  const antes = props.contact.name;
  const pronto = await pedir('usar', () =>
    ContactAPI.usarNomeDoWhatsapp(props.contact.id, sugestao.value)
  );
  if (!pronto) return;
  troca.value = antes ? { nome: antes, novo: conhecido } : null;
  focar(troca.value ? desfazerRef : lapis);
};

const desfazer = async () => {
  if (Date.now() < aceitaToqueEm) return;
  const { nome: antes, automatica } = troca.value;
  const agora = props.contact.name;
  const pronto = await pedir('desfazer', () =>
    automatica
      ? ContactAPI.desfazerNomeDoWhatsapp(props.contact.id)
      : gravar(antes)
  );
  if (!pronto) return;
  troca.value = null;
  // Tocou sem querer: o cartão volta, até a pessoa sair da conversa.
  if (automatica) sugestao.value = agora;
  focar(lapis);
};
</script>

<template>
  <form
    v-if="editando"
    class="flex flex-col"
    @submit.prevent="salvar"
    @keydown.esc.stop.prevent="cancelar"
  >
    <label :for="idDoCampo" class="mb-2 text-sm font-medium text-n-slate-12">
      {{ t(`${P}.CAMPO`) }}
    </label>
    <input
      :id="idDoCampo"
      ref="campo"
      v-model="rascunho"
      type="text"
      autocomplete="off"
      :maxlength="TAMANHO_MAXIMO"
      :aria-invalid="erro === 'salvar'"
      :aria-describedby="erro === 'salvar' ? idDoErro : undefined"
      class="w-full h-12 px-3 text-base border-0 rounded-lg reset-base !mb-0 bg-n-surface-1 text-n-slate-12 outline outline-2 -outline-offset-2"
      :class="
        erro === 'salvar'
          ? 'outline-n-ruby-9 focus:outline-n-ruby-9'
          : 'outline-n-brand focus:outline-n-brand'
      "
    />
    <p
      v-if="erro === 'salvar'"
      :id="idDoErro"
      role="alert"
      class="m-0 mt-1 text-sm text-n-ruby-11"
    >
      {{ t(`${P}.NAO_SALVOU`) }}
    </p>
    <div class="flex gap-3 mt-6 mb-3">
      <Button
        type="button"
        :label="t(`${P}.CANCELAR`)"
        slate
        faded
        lg
        class="flex-1 !text-sm !font-semibold"
        :disabled="Boolean(ocupado)"
        @click="cancelar"
      />
      <Button
        type="submit"
        :label="t(`${P}.SALVAR`)"
        lg
        class="flex-1 !text-sm !font-semibold"
        :is-loading="ocupado === 'salvar'"
        :disabled="Boolean(ocupado) || !rascunho.trim()"
      />
    </div>
  </form>
  <template v-else>
    <div class="flex items-center gap-3">
      <Avatar :src="contact.thumbnail" :name="nome" :size="48" rounded-full />
      <h2
        class="flex-1 min-w-0 m-0 text-lg font-semibold leading-6 break-words text-n-slate-12"
      >
        <button
          v-if="podeEditar"
          ref="lapis"
          type="button"
          data-editar-nome
          :aria-label="t(`${P}.EDITAR_NOME`, { nome })"
          class="flex items-center justify-between w-full gap-3 p-0 text-lg font-semibold leading-6 rounded-lg text-start min-h-12 text-n-slate-12"
          @click="editar"
        >
          <span class="min-w-0 break-words">{{ nome }}</span>
          <span
            class="flex-shrink-0 i-lucide-pencil size-5 text-n-slate-11"
            aria-hidden="true"
          />
        </button>
        <template v-else>{{ nome }}</template>
      </h2>
    </div>
    <div
      v-if="podeEditar && troca"
      data-nome-trocado
      class="px-4 pt-1 rounded-xl bg-n-slate-2 dark:bg-n-slate-3"
      :class="troca.automatica || erro === 'desfazer' ? 'pb-4' : 'pb-1'"
    >
      <div class="flex items-center justify-between gap-3">
        <div role="status" class="flex items-center min-w-0 gap-2 text-sm">
          <span
            class="flex-shrink-0 i-lucide-check size-4 text-n-slate-12"
            aria-hidden="true"
          />
          <span class="min-w-0 text-n-slate-12">
            {{ t(troca.automatica ? `${P}.ATUALIZADO` : `${P}.TROCADO`) }}
          </span>
        </div>
        <Button
          ref="desfazerRef"
          type="button"
          :label="t(`${P}.DESFAZER`)"
          link
          sm
          class="flex-shrink-0 min-h-11"
          :is-loading="ocupado === 'desfazer'"
          :disabled="Boolean(ocupado)"
          @click="desfazer"
        />
      </div>
      <p
        v-if="troca.automatica"
        :title="troca.nome"
        class="m-0 text-sm break-words line-clamp-2 text-n-slate-11"
      >
        {{ t(`${P}.ANTES`, { nome: troca.nome }) }}
      </p>
      <p
        v-if="erro === 'desfazer'"
        role="alert"
        class="m-0 text-sm text-n-ruby-11"
        :class="troca.automatica && 'mt-1'"
      >
        {{ t(`${P}.NAO_DESFEZ`) }}
      </p>
    </div>
    <div
      v-else-if="podeEditar && sugestao"
      data-nome-sugerido
      class="p-4 rounded-xl bg-n-slate-2 dark:bg-n-slate-3"
    >
      <p class="m-0 text-sm text-n-slate-11">{{ t(`${P}.NO_WHATSAPP`) }}</p>
      <p class="m-0 text-base font-semibold break-words text-n-slate-12">
        {{ sugestao }}
      </p>
      <Button
        type="button"
        :label="t(`${P}.USAR`)"
        faded
        class="w-full mt-4 min-h-11 !font-semibold !text-n-blue-12"
        :is-loading="ocupado === 'usar'"
        :disabled="Boolean(ocupado)"
        @click="usar"
      />
      <p
        v-if="erro === 'usar'"
        role="alert"
        class="m-0 mt-1 text-sm text-n-ruby-11"
      >
        {{ t(`${P}.NAO_SALVOU`) }}
      </p>
    </div>
  </template>
</template>
