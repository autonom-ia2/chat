<script setup>
import { computed, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import CampoErro from '../../../agentes/components/CampoErro.vue';
import { CLASSE_DO_CAMPO, anelDoCampo } from '../../../agentes/utils/campo';
import { quando } from './quando';
import { useConexaoDaCotacao } from './useConexaoDaCotacao';

// #3703 PR 2 — o destaque do topo quando o Aggilizador parou de aceitar a senha de uma conexão que já cotava. Diz o
// que aconteceu e desde quando, e leva à senha nova no mesmo lugar: a pessoa não procura o formulário na página.
// Três níveis (decisão 10): a primeira recusa; "também não aceitou" (com o aviso do bloqueio); e, na 3ª seguida, a
// tela para de oferecer a tentativa até a pessoa dizer que já conferiu no próprio Aggilizador.
const props = defineProps({
  // O nome do agente para "a {agente} volta a cotar"; vazio quando não há agente.
  agente: { type: String, default: '' },
});

const { t } = useI18n();
const NS = 'INSURANCE.CONEXAO_NOVA';
const base = `senha-nova-${useId()}`;

const {
  conexao,
  nivelDaSenha,
  recusas,
  foraDesde,
  enviando,
  erroAoTrocar,
  trocarSenha,
} = useConexaoDaCotacao();

// "Também não aceitou" já abre o formulário: a pessoa acabou de digitar e quer corrigir.
const aberto = ref(nivelDaSenha.value === 'de_novo');
// Cada recusa nova decide de novo: na 3ª em diante o formulário fecha, mesmo depois do "Já entrei no Aggilizador".
watch(recusas, () => {
  aberto.value = nivelDaSenha.value === 'de_novo';
});

const senha = ref('');
const usuario = ref('');
const mostrarSenha = ref(false);
const trocarUsuario = ref(false);
const faltando = ref([]);

const desde = computed(() =>
  foraDesde.value
    ? t(`${NS}.SENHA.MUDOU.DESDE`, { quando: quando(t, foraDesde.value) })
    : ''
);

const titulo = computed(() => {
  if (nivelDaSenha.value === 'terceira')
    return t(`${NS}.SENHA.TERCEIRA.TITULO`);
  if (nivelDaSenha.value === 'de_novo') return t(`${NS}.SENHA.DE_NOVO.TITULO`);
  if (aberto.value) return t(`${NS}.SENHA.FORM.TITULO`);
  return t(`${NS}.SENHA.MUDOU.TITULO`);
});

const texto = computed(() => {
  if (nivelDaSenha.value === 'terceira') return t(`${NS}.SENHA.TERCEIRA.TEXTO`);
  if (nivelDaSenha.value === 'de_novo') return t(`${NS}.SENHA.DE_NOVO.TEXTO`);
  if (aberto.value) return '';
  const mudou = props.agente
    ? t(`${NS}.SENHA.MUDOU.TEXTO`, { agente: props.agente })
    : t(`${NS}.SENHA.MUDOU.TEXTO_SEM_AGENTE`);
  return [desde.value, mudou].filter(Boolean).join(' ');
});

const abrir = () => {
  aberto.value = true;
};
const cancelar = () => {
  aberto.value = false;
  senha.value = '';
  usuario.value = '';
  trocarUsuario.value = false;
  faltando.value = [];
};

const mexeu = campo => {
  faltando.value = faltando.value.filter(c => c !== campo);
};

const salvar = async () => {
  const password = senha.value;
  const username = trocarUsuario.value ? usuario.value.trim() : undefined;
  faltando.value = [
    !password && 'senha',
    trocarUsuario.value && !username && 'usuario',
  ].filter(Boolean);
  if (faltando.value.length) return;
  // A senha só existe no campo enquanto a pessoa digita; se o envio não voltar, ela fica para tentar de novo.
  if (await trocarSenha({ username, password })) {
    senha.value = '';
    usuario.value = '';
    trocarUsuario.value = false;
  }
};

const CAMPO = CLASSE_DO_CAMPO;
</script>

<template>
  <div
    data-senha-recusada
    :data-nivel="nivelDaSenha"
    :data-aberto="aberto ? 'sim' : 'nao'"
    class="flex flex-col gap-4 p-5 shadow-sm sm:flex-row sm:items-start rounded-2xl bg-n-solid-1 text-n-slate-12"
  >
    <span
      aria-hidden="true"
      class="flex items-center justify-center rounded-xl shrink-0 size-10 bg-n-ruby-3 text-n-ruby-11"
    >
      <span class="i-lucide-key-round size-5" />
    </span>
    <div class="flex flex-col flex-1 gap-2 min-w-0">
      <!-- Só o aviso é lido como alerta; o formulário, não. -->
      <div role="alert" class="flex flex-col gap-2">
        <p class="m-0 text-base font-semibold">{{ titulo }}</p>
        <p v-if="texto" class="m-0 text-sm text-n-slate-11">{{ texto }}</p>
      </div>

      <form
        v-if="aberto"
        data-form-senha-nova
        class="flex flex-col gap-4 mt-1"
        novalidate
        @submit.prevent="salvar"
      >
        <p
          v-if="nivelDaSenha === 'de_novo'"
          data-aviso-bloqueio
          class="flex items-start gap-2 p-3 m-0 text-sm rounded-xl bg-n-amber-2 text-n-slate-12 ring-1 ring-inset ring-n-amber-6"
        >
          <span
            aria-hidden="true"
            class="i-lucide-triangle-alert size-4 mt-0.5 shrink-0 text-n-amber-11"
          />
          {{ t(`${NS}.SENHA.DE_NOVO.AVISO`) }}
        </p>
        <p
          v-if="erroAoTrocar"
          data-erro-ao-trocar
          class="m-0 text-sm text-n-ruby-11"
        >
          {{ t(`${NS}.SENHA.FORM.ERRO`) }}
        </p>

        <div class="flex flex-col gap-1 max-w-md">
          <label
            :for="`${base}-senha`"
            class="text-sm font-medium text-n-slate-12"
          >
            {{ t(`${NS}.SENHA.FORM.SENHA`) }}
          </label>
          <div class="relative">
            <input
              :id="`${base}-senha`"
              v-model="senha"
              data-campo-senha-nova
              :type="mostrarSenha ? 'text' : 'password'"
              autocomplete="new-password"
              autocapitalize="none"
              autocorrect="off"
              spellcheck="false"
              class="pe-12"
              :disabled="enviando"
              :aria-invalid="faltando.includes('senha') ? 'true' : 'false'"
              :aria-describedby="
                faltando.includes('senha') ? `${base}-senha-erro` : undefined
              "
              :class="[CAMPO, anelDoCampo(faltando.includes('senha'))]"
              @input="mexeu('senha')"
            />
            <button
              type="button"
              data-mostrar-senha-nova
              :aria-label="
                mostrarSenha
                  ? t(`${NS}.FORM.ESCONDER`)
                  : t(`${NS}.FORM.MOSTRAR`)
              "
              :aria-pressed="mostrarSenha ? 'true' : 'false'"
              :aria-controls="`${base}-senha`"
              :disabled="enviando"
              class="absolute inset-y-0 grid p-0 end-0 w-11 place-items-center rounded-e-xl text-n-slate-11 hover:text-n-slate-12 disabled:opacity-60 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
              @click="mostrarSenha = !mostrarSenha"
            >
              <span
                class="size-5"
                :class="mostrarSenha ? 'i-lucide-eye-off' : 'i-lucide-eye'"
                aria-hidden="true"
              />
            </button>
          </div>
          <CampoErro
            v-if="faltando.includes('senha')"
            :id="`${base}-senha-erro`"
            :texto="t(`${NS}.SENHA.FORM.FALTA_SENHA`)"
          />
        </div>

        <div v-if="trocarUsuario" class="flex flex-col gap-1 max-w-md">
          <label
            :for="`${base}-usuario`"
            class="text-sm font-medium text-n-slate-12"
          >
            {{ t(`${NS}.SENHA.FORM.USUARIO`) }}
          </label>
          <input
            :id="`${base}-usuario`"
            v-model="usuario"
            data-campo-usuario-novo
            type="text"
            autocomplete="off"
            autocapitalize="none"
            autocorrect="off"
            spellcheck="false"
            :disabled="enviando"
            :aria-invalid="faltando.includes('usuario') ? 'true' : 'false'"
            :aria-describedby="
              faltando.includes('usuario') ? `${base}-usuario-erro` : undefined
            "
            :class="[CAMPO, anelDoCampo(faltando.includes('usuario'))]"
            @input="mexeu('usuario')"
          />
          <CampoErro
            v-if="faltando.includes('usuario')"
            :id="`${base}-usuario-erro`"
            :texto="t(`${NS}.SENHA.FORM.FALTA_USUARIO`)"
          />
        </div>
        <div v-else class="flex flex-wrap items-center gap-x-2 gap-y-1">
          <span
            v-if="conexao.username_hint"
            data-mesmo-usuario
            class="text-sm text-n-slate-11"
          >
            {{
              t(`${NS}.SENHA.FORM.MESMO_USUARIO`, {
                usuario: conexao.username_hint,
              })
            }}
          </span>
          <button
            type="button"
            data-usuario-mudou
            class="min-h-11 p-0 text-sm font-medium bg-transparent border-0 text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 rounded"
            :disabled="enviando"
            @click="trocarUsuario = true"
          >
            {{ t(`${NS}.SENHA.FORM.USUARIO_MUDOU`) }}
          </button>
        </div>

        <div class="flex flex-wrap gap-3">
          <AgenteBotao
            data-salvar-senha
            type="submit"
            tamanho="lg"
            :carregando="enviando"
            :rotulo-carregando="t(`${NS}.SENHA.FORM.SALVANDO`)"
          >
            {{ t(`${NS}.SENHA.FORM.SALVAR`) }}
          </AgenteBotao>
          <AgenteBotao
            data-cancelar-senha
            variante="fantasma"
            tamanho="lg"
            :desabilitado="enviando"
            @click="cancelar"
          >
            {{ t(`${NS}.SENHA.FORM.CANCELAR`) }}
          </AgenteBotao>
        </div>
        <p class="flex items-start gap-2 m-0 text-sm text-n-slate-11">
          <span
            aria-hidden="true"
            class="i-lucide-lock size-4 mt-0.5 shrink-0 text-n-slate-11"
          />
          {{ t(`${NS}.SENHA.FORM.COFRE`) }}
        </p>
      </form>

      <div v-else class="flex flex-col items-start gap-2 mt-1">
        <AgenteBotao data-digitar-senha tamanho="lg" @click="abrir">
          {{
            nivelDaSenha === 'terceira'
              ? t(`${NS}.SENHA.TERCEIRA.BOTAO`)
              : t(`${NS}.SENHA.MUDOU.BOTAO`)
          }}
        </AgenteBotao>
        <p class="m-0 text-sm text-n-slate-11">
          {{ t(`${NS}.SENHA.MUDOU.NAO_SABE`) }}
        </p>
      </div>
    </div>
  </div>
</template>
