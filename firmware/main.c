/******************************************************************************
* Copyright (C) 2002 - 2021 Xilinx, Inc.  All rights reserved.
* Copyright (c) 2022 - 2023 Advanced Micro Devices, Inc. All Rights Reserved.
* SPDX-License-Identifier: MIT
******************************************************************************/

/******************************************************************************/
/**
*
* @file xuartlite_polled_example.c
*
* This file contains a design example using the UartLite driver (XUartLite) and
* hardware device using the polled mode.
*
* @note
*
* The user must provide a physical loopback such that data which is
* transmitted will be received.
*
* MODIFICATION HISTORY:
* <pre>
* Ver   Who  Date	 Changes
* ----- ---- -------- -----------------------------------------------
* 1.00a jhl  02/13/02 First release
* 1.00a sv   06/13/05 Minor changes to comply to Doxygen and coding guidelines
* 2.00a ktn  10/20/09 Updated this example to wait for valid data in receive
*		      fifo instead of Tx fifo empty to update receive buffer
*		      and minor changes as per coding guidelines.
* 3.2   ms   01/23/17 Added xil_printf statement in main function to
*                     ensure that "Successfully ran" and "Failed" strings
*                     are available in all examples. This is a fix for
*                     CR-965028.
* 3.9   gm   07/08/23 Added SDT support
* </pre>
******************************************************************************/

/***************************** Include Files *********************************/

#include "xparameters.h"
#include "platform.h"
#include "xstatus.h"
#include "xuartlite.h"
#include "xil_printf.h"
#include "filter0.h"
#include "filter1.h"
#include "filter2.h"
#include "filter3.h"
#include "filter4.h"
#include "filter5.h"
#include "filter6.h"
#include "filter7.h"
#include "filter8.h"
#include "filter9.h"
#include "filter10.h"
#include "filter11.h"
#include "filter12.h"
#include "input.h"

/************************** Constant Definitions *****************************/

/*
 * The following constants map to the XPAR parameters created in the
 * xparameters.h file. They are defined here such that a user can easily
 * change all the needed parameters in one place.
 */
#ifndef SDT
#define UARTLITE_DEVICE_ID	XPAR_UARTLITE_0_DEVICE_ID
#else
#define XUARTLITE_BASEADDRESS	XPAR_XUARTLITE_0_BASEADDR
#endif

/*
 * The following constant controls the length of the buffers to be sent
 * and received with the UartLite, this constant must be 16 bytes or less since
 * this is a single threaded non-interrupt driven example such that the
 * entire buffer will fit into the transmit and receive FIFOs of the UartLite.
 */
#define TEST_BUFFER_SIZE 26
#define EQ_BASE_ADDR 0x10000
#define NOT_DONE_SIGNAL 0x00010000
#define FILTER_SIZE 279

/**************************** Type Definitions *******************************/


/***************** Macros (Inline Functions) Definitions *********************/


/************************** Function Prototypes ******************************/
#ifndef SDT
int UartLitePolledExample(u16 DeviceId);
#else
int UartLitePolledExample(UINTPTR BaseAddress);
#endif

/************************** Variable Definitions *****************************/

XUartLite UartLite;		/* Instance of the UartLite Device */
short* filters[13] = {filter0, filter1, filter2, filter3, filter4, filter5, filter6, filter7, filter8, filter9, filter10, filter11, filter12};
short initial_atten_factors[13] = {0x4000, 0x4000, 0x4000, 0x4000, 0x4000, 0x4000, 0x4000, 0x4000, 0x4000, 0x4000, 0x4000, 0x4000, 0x4000};

/*
 * The following buffers are used in this example to send and receive data
 * with the UartLite.
 */
u8 SendBuffer[TEST_BUFFER_SIZE];	/* Buffer for Transmitting Data */
u8 RecvBuffer[TEST_BUFFER_SIZE];	/* Buffer for Receiving Data */

/*****************************************************************************/
/**
*
* Main function to call the Uartlite polled example.
*
*
* @return	XST_SUCCESS if successful, otherwise XST_FAILURE.
*
* @note		None.
*
******************************************************************************/
int main()
{
	init_platform();
    xil_printf("Starting...\n");

    int Status;
    unsigned int ReceivedCount = 0;
    int Index;

    volatile unsigned int* RESET_PTR = (unsigned int*)EQ_BASE_ADDR;
    volatile unsigned int* BUFFER_WRITE_PTR = (unsigned int*)(EQ_BASE_ADDR + 0x10);
    volatile unsigned int* BUFFER_WRITE_PTR_RIGHT = (unsigned int*)(EQ_BASE_ADDR + 0x14);
    volatile unsigned int* FILTER_SEL_PTR = (unsigned int*)(EQ_BASE_ADDR + 0x18);
    volatile unsigned int* ENABLE_PTR = (unsigned int*)(EQ_BASE_ADDR + 0x1C);
    volatile unsigned int* FILTER_WRITE_PTR = (unsigned int*)(EQ_BASE_ADDR + 0x20);
    volatile unsigned int* ATTEN_WRITE_PTR = (unsigned int*)(EQ_BASE_ADDR + 0x24);
    volatile unsigned int* CONV_CYCLES_WRITE_PTR = (unsigned int*)(EQ_BASE_ADDR + 0x28);
    volatile unsigned int* ADC_DATA_WIDTH_WRITE_PTR = (unsigned int*)(EQ_BASE_ADDR + 0x2C);
    volatile unsigned int* DAC_DATA_WIDTH_WRITE_PTR = (unsigned int*)(EQ_BASE_ADDR + 0x30);

#ifndef SDT
    Status = XUartLite_Initialize(&UartLite, UARTLITE_DEVICE_ID);
#else
    Status = XUartLite_Initialize(&UartLite, XUARTLITE_BASEADDRESS);
#endif

    if (Status != XST_SUCCESS) {
        return XST_FAILURE;
    }

    *RESET_PTR = 1;

    // TODO: Write initial buffer values to each channel
    for(int i = 0; i < FILTER_SIZE; i++){
    	*BUFFER_WRITE_PTR = 0;
    }

    for(int i = 0; i < FILTER_SIZE; i++){
    	*BUFFER_WRITE_PTR_RIGHT = 0;
    }

    for(Index = 0; Index < 13; Index++){
        // TODO: Write attenuation factors and filter coefficients
    	*FILTER_SEL_PTR = Index;
    	*ATTEN_WRITE_PTR = initial_atten_factors[Index];
    	for(int j = 0; j < FILTER_SIZE; j++){
    		*FILTER_WRITE_PTR = filters[Index][j];
    	}
    }

    // Configure SPI controllers
    *CONV_CYCLES_WRITE_PTR = 300;
    *ADC_DATA_WIDTH_WRITE_PTR = 16;
    *DAC_DATA_WIDTH_WRITE_PTR = 24;

    // Enable the equalizer
    *ENABLE_PTR = 1;

    xil_printf("Equalizer Ready");
    while(1){
        ReceivedCount = 0;

        while(1){
            ReceivedCount += XUartLite_Recv(&UartLite,
                RecvBuffer + ReceivedCount,
                TEST_BUFFER_SIZE - ReceivedCount);

            if (ReceivedCount == TEST_BUFFER_SIZE){
                break;
            }
        }

        // TODO: Decode coefficient values and write them
        for(Index = 0; Index < 13; Index++){
        	*FILTER_SEL_PTR = Index;
        	*ATTEN_WRITE_PTR = ((RecvBuffer[2 * Index] << 8) | (RecvBuffer[2 * Index + 1]));
        }
    }
}


/****************************************************************************/
/**
* This function does a minimal test on the UartLite device and driver as a
* design example. The purpose of this function is to illustrate
* how to use the XUartLite component.
*
* This function sends data and expects to receive the data through the UartLite
* such that a  physical loopback must be done with the transmit and receive
* signals of the UartLite.
*
* This function polls the UartLite and does not require the use of interrupts.
*
* @param	DeviceId is the Device ID of the UartLite and is the
*		XPAR_<uartlite_instance>_DEVICE_ID value from xparameters.h.
*
* @return	XST_SUCCESS if successful, XST_FAILURE if unsuccessful.
*
*
* @note
*
* This function calls the UartLite driver functions in a blocking mode such that
* if the transmit data does not loopback to the receive, this function may
* not return.
*
****************************************************************************/
#ifndef SDT
int UartLitePolledExample(u16 DeviceId)
#else
int UartLitePolledExample(UINTPTR BaseAddress)
#endif
{
	int Status;
	unsigned int SentCount;
	unsigned int ReceivedCount = 0;
	int Index;

	/*
	 * Initialize the UartLite driver so that it is ready to use.
	 */
#ifndef	SDT
	Status = XUartLite_Initialize(&UartLite, DeviceId);
#else
	Status = XUartLite_Initialize(&UartLite, BaseAddress);
#endif
	if (Status != XST_SUCCESS) {
		return XST_FAILURE;
	}

	/*
	 * Perform a self-test to ensure that the hardware was built correctly.
	 */
	Status = XUartLite_SelfTest(&UartLite);
	if (Status != XST_SUCCESS) {
		return XST_FAILURE;
	}

	/*
	 * Initialize the send buffer bytes with a pattern to send and the
	 * the receive buffer bytes to zero.
	 */
	for (Index = 0; Index < TEST_BUFFER_SIZE; Index++) {
		SendBuffer[Index] = Index;
		RecvBuffer[Index] = 0;
	}

	/*
	 * Send the buffer through the UartLite waiting til the data can be sent
	 * (block), if the specified number of bytes was not sent successfully,
	 * then an error occurred.
	 */
//	SentCount = XUartLite_Send(&UartLite, SendBuffer, TEST_BUFFER_SIZE);
//	if (SentCount != TEST_BUFFER_SIZE) {
//		return XST_FAILURE;
//	}

	/*
	 * Receive the number of bytes which is transferred.
	 * Data may be received in fifo with some delay hence we continuously
	 * check the receive fifo for valid data and update the receive buffer
	 * accordingly.
	 */
	while (1) {
		ReceivedCount += XUartLite_Recv(&UartLite,
						RecvBuffer + ReceivedCount,
						TEST_BUFFER_SIZE - ReceivedCount);
		if (ReceivedCount == TEST_BUFFER_SIZE) {
			break;
		}
	}

	/*
	 * Check the receive buffer data against the send buffer and verify the
	 * data was correctly received.
	 */
	for (Index = 0; Index < TEST_BUFFER_SIZE; Index++) {
		if (SendBuffer[Index] != RecvBuffer[Index]) {
			return XST_FAILURE;
		}
	}

	return XST_SUCCESS;
}
