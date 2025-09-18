const AWS = require('aws-sdk');

// Initialize AWS services
const s3 = new AWS.S3();
const sqs = new AWS.SQS();

exports.handler = async (event) => {
    console.log('Received event:', JSON.stringify(event, null, 2));
    
    // Handle CORS preflight OPTIONS request
    if (event.httpMethod === 'OPTIONS') {
        return {
            statusCode: 200,
            headers: {
                'Access-Control-Allow-Origin': '*', // HTTP API Gateway CORS handles origin validation
                'Access-Control-Allow-Headers': 'Content-Type,X-Amz-Date,Authorization,X-Api-Key,X-Amz-Security-Token',
                'Access-Control-Allow-Methods': 'POST,OPTIONS'
            },
            body: ''
        };
    }
    
    try {
        // Debug: Log the entire event to understand the structure
        console.log('Raw event structure:', JSON.stringify(event, null, 2));
        
        // Parse the request body
        let body;
        if (event.body) {
            // If coming from API Gateway, body will be a string
            body = typeof event.body === 'string' ? JSON.parse(event.body) : event.body;
        } else {
            // If testing directly or coming from another source, the data might be in the event directly
            body = event;
        }
        
        console.log('Parsed body:', JSON.stringify(body, null, 2));
        
        // Handle test payloads
        if (body.test) {
            return {
                statusCode: 200,
                headers: {
                    'Content-Type': 'application/json',
                    'Access-Control-Allow-Origin': '*'
                },
                body: JSON.stringify({
                    success: true,
                    message: 'Test successful',
                    receivedData: body
                })
            };
        }
        
        const { 
            pdfBuffer, 
            fileName, 
            submitterEmail, 
            cityPlannerEmail,
            address, 
            parcelNumber, 
            city, 
            county, 
            projectSummary 
        } = body;

        // Validate required fields
        if (!pdfBuffer || !fileName || !submitterEmail || !address) {
            return {
                statusCode: 400,
                headers: {
                    'Content-Type': 'application/json',
                    'Access-Control-Allow-Origin': '*'
                },
                body: JSON.stringify({
                    success: false,
                    error: 'Missing required fields: pdfBuffer, fileName, submitterEmail, address'
                })
            };
        }

        // Generate unique ID for this submission
        const submissionId = `submission-${Date.now()}-${Math.random().toString(36).substring(7)}`;
        
        console.log(`Processing submission: ${submissionId}`);
        
        // Upload PDF to S3
        const s3Key = `plans/${submissionId}/${fileName}`;
        
        console.log(`Uploading to S3: ${s3Key}`);
        console.log(`PDF Buffer length: ${pdfBuffer.length}`);
        
        // Handle PDF buffer - it should be base64 encoded
        let pdfBufferData;
        try {
            pdfBufferData = Buffer.from(pdfBuffer, 'base64');
            console.log(`Decoded buffer size: ${pdfBufferData.length} bytes`);
        } catch (error) {
            console.error('Error decoding base64 PDF buffer:', error);
            throw new Error('Invalid PDF buffer format. Expected base64 encoded data.');
        }
        
        await s3.putObject({
            Bucket: process.env.S3_BUCKET_NAME,
            Key: s3Key,
            Body: pdfBufferData,
            ContentType: 'application/pdf',
            Metadata: {
                submissionId: submissionId,
                submitterEmail: submitterEmail,
                originalFileName: fileName
            }
        }).promise();

        console.log(`PDF uploaded to S3: ${s3Key}`);

        // Prepare message for SQS
        const message = {
            submissionId,
            s3Key,
            fileName,
            submitterEmail,
            cityPlannerEmail: cityPlannerEmail || 'planner@civicstream.com', // Default fallback
            projectDetails: {
                address,
                parcelNumber,
                city,
                county,
                projectSummary: projectSummary || ''
            },
            timestamp: new Date().toISOString()
        };

        // Send message to SQS for processing
        console.log(`Sending message to SQS for submission: ${submissionId}`);
        
        await sqs.sendMessage({
            QueueUrl: process.env.SQS_QUEUE_URL,
            MessageBody: JSON.stringify(message),
            MessageAttributes: {
                submissionId: {
                    DataType: 'String',
                    StringValue: submissionId
                },
                submitterEmail: {
                    DataType: 'String',
                    StringValue: submitterEmail
                }
            }
        }).promise();

        console.log(`Message sent to SQS for submission: ${submissionId}`);

        // Return success response
        return {
            statusCode: 200,
            headers: {
                'Content-Type': 'application/json',
                'Access-Control-Allow-Origin': '*',
                'Access-Control-Allow-Headers': 'Content-Type',
                'Access-Control-Allow-Methods': 'POST, OPTIONS'
            },
            body: JSON.stringify({
                success: true,
                message: 'Plan submitted successfully. You will receive results via email when processing is complete.',
                submissionId,
                estimatedProcessingTime: '3-5 minutes'
            })
        };

    } catch (error) {
        console.error('Error processing request:', error);
        
        return {
            statusCode: 500,
            headers: {
                'Content-Type': 'application/json',
                'Access-Control-Allow-Origin': '*'
            },
            body: JSON.stringify({
                success: false,
                error: 'Internal server error: ' + error.message,
                requestId: event.requestContext?.requestId || 'unknown'
            })
        };
    }
};