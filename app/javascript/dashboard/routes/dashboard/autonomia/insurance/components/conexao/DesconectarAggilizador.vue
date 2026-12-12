<script setup>
import { computed, ref, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import AutonomiaInsuranceAPI from 'dashboard/api/autonomiaInsurance';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import { useConexaoDaCotacao } from './useConexaoDaCotacao';
import { useTrocaASenha } from './useTrocaASenha';
import { useFalhaDaConexao } from './useFalhaDaConexao';

// #3703 PR 5 — desconectar deixou de ser um clique (decisão 3). É um link discreto no fim de "Sua conexão" e abre a
// confirmação: primeiro a saída real ("Trocou a senha? Não precisa desconectar"), depois o que se perde. A carteira
// de seguros é de toda conta de seguros (#2902), então o item dela sempre aparece.
const { t } = useI18n();
const NS = 'INSURANCE.CONEXAO_NOVA.FALHA.DESCONECTAR';
const base = `desconectar-${useId()}`;
const { agente, situacaoDoAgente, conexao, ocupado, trocar } =
  useConexaoDaCotacao();
const { config: falha } = useFalhaDaConexao();
const { aberta: senhaNovaAberta } = useTrocaASenha();

const dialogo = ref(null);
const desconectando = ref(false);
const erro = ref(false);

// Numa falha o agente já parou: o diálogo não diz que ele "para de cotar".
const cotando = computed(
  () => situacaoDoAgente.value === 'cotando' && !falha.value
);
const nome = computed(
  () => agente.value?.name?.trim() || t('INSURANCE.AGENTE_NOVO.SEM_NOME')
);
// Trocar a senha só faz sentido com a conexão funcionando; com ela fora, a tela já mostra o que fazer no topo.
const podeTrocar = computed(() => conexao.value.status === 'ready');

const abrir = () => {
  erro.value = false;
  dialogo.value?.open();
};
const fechar = () => dialogo.value?.close();

const digitarSenhaNova = () => {
  senhaNovaAberta.value = true;
  fechar();
};

const desconectar = async () => {
  if (ocupado.value) return;
  desconectando.value = true;
  ocupado.value = true;
  erro.value = false;
  try {
    const { data } = await AutonomiaInsuranceAPI.removeConnection();
    trocar(data.payload);
    fechar();
  } catch (e) {
    erro.value = true;
  } finally {
    desconectando.value = false;
    ocupado.value = false;
  }
};
</script>

<template>
  <div data-desconectar>
    <button
      type="button"
      data-abrir-desconectar
      :disabled="ocupado"
      class="inline-flex items-center gap-1.5 p-0 text-sm font-medium bg-transparent border-0 rounded min-h-11 text-n-ruby-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-ruby-11"
      @click="abrir"
    >
      <span class="i-lucide-unplug size-4 shrink-0" aria-hidden="true" />
      {{ t(`${NS}.LINK`) }}
    </button>
    <Dialog
      ref="dialogo"
      type="alert"
      width="md"
      mobile-margin
      :title="t(`${NS}.TITULO`)"
      :disable-close="desconectando"
    >
      <div data-dialogo-desconectar class="flex flex-col gap-4">
        <div
          v-if="podeTrocar"
          data-trocou-a-senha
          class="flex items-start gap-3 p-4 rounded-2xl bg-n-blue-2 ring-1 ring-inset ring-n-blue-6"
        >
          <span
            aria-hidden="true"
            class="i-lucide-key-round size-5 shrink-0 text-n-blue-11"
          />
          <div class="flex flex-col items-start gap-2 min-w-0">
            <p class="m-0 text-base font-semibold text-n-slate-12">
              {{ t(`${NS}.TROCOU_TITULO`) }}
            </p>
            <p class="m-0 text-sm text-n-slate-12">
              {{ t(`${NS}.TROCOU_TEXTO`) }}
            </p>
            <AgenteBotao
              data-digitar-senha-nova
              variante="contorno"
              :desabilitado="desconectando"
              @click="digitarSenhaNova"
            >
              {{ t(`${NS}.TROCOU_BOTAO`) }}
            </AgenteBotao>
          </div>
        </div>
        <div class="flex flex-col gap-2">
          <p :id="`${base}-se`" class="m-0 text-sm font-medium text-n-slate-12">
            {{ t(`${NS}.SE`) }}
          </p>
          <ul
            :aria-labelledby="`${base}-se`"
            class="flex flex-col gap-1 m-0 text-sm list-disc ps-5 text-n-slate-12"
          >
            <li>
              {{
                cotando
                  ? t(`${NS}.PARA`, { agente: nome })
                  : t(`${NS}.PARA_SEM_AGENTE`)
              }}
            </li>
            <li>{{ t(`${NS}.CARTEIRA`) }}</li>
            <li>{{ t(`${NS}.SENHA`) }}</li>
          </ul>
        </div>
        <p
          v-if="erro"
          data-erro-ao-desconectar
          role="alert"
          class="flex items-start gap-2 m-0 text-sm text-n-slate-12"
        >
          <span
            aria-hidden="true"
            class="i-lucide-circle-alert size-4 mt-0.5 shrink-0 text-n-ruby-11"
          />
          {{ t(`${NS}.ERRO`) }}
        </p>
      </div>
      <template #footer>
        <div class="flex flex-wrap justify-end gap-2">
          <AgenteBotao
            data-nao-desconectar
            variante="contorno"
            :desabilitado="desconectando"
            @click="fechar"
          >
            {{ t(`${NS}.NAO`) }}
          </AgenteBotao>
          <AgenteBotao
            data-confirmar-desconectar
            variante="perigo"
            :carregando="desconectando"
            :desabilitado="ocupado && !desconectando"
            @click="desconectar"
          >
            {{
              cotando
                ? t(`${NS}.SIM`, { agente: nome })
                : t(`${NS}.SIM_SEM_AGENTE`)
            }}
          </AgenteBotao>
        </div>
      </template>
    </Dialog>
  </div>
</template>
